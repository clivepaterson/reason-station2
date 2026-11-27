import json
import logging
import os
import time
import uuid

import boto3
from boto3.dynamodb.conditions import Attr
from botocore.config import Config

LOG = logging.getLogger(__name__)
LOG.setLevel(logging.INFO)
CONFIG = Config(connect_timeout=2, read_timeout=3,
                retries={"total_max_attempts": 2, "mode": "standard"})
ECS = boto3.client("ecs", config=CONFIG)
SECRETS = boto3.client("secretsmanager", config=CONFIG)
TABLE = boto3.resource("dynamodb", config=CONFIG).Table(os.environ["LEASE_TABLE"])
SECRET_ARN = os.environ["SECRET_ARN"]

def handler(event, context):
    if not isinstance(event, dict):
        raise ValueError("Expected an SQS event object")
    records = event.get("Records", [])
    if not isinstance(records, list) or len(records) != 1:
        raise ValueError("Expected exactly one SQS record")
    message = json.loads(records[0]["body"])
    if not isinstance(message, dict):
        raise ValueError("Expected a rotation event object")
    detail = message.get("detail")
    if (message.get("source") != "aws.secretsmanager"
            or message.get("detail-type") != "Secret Label Updated"
            or not isinstance(message.get("resources"), list)
            or SECRET_ARN not in message["resources"]
            or not isinstance(detail, dict)
            or detail.get("labelUpdated") != "AWSCURRENT"):
        raise ValueError("Unexpected rotation event source, secret or label")
    version = detail.get("versionId")
    event_id = message.get("id")
    if (not isinstance(version, str) or not version.strip()
            or not isinstance(detail.get("name"), str) or not detail["name"].strip()):
        raise ValueError("Rotation event requires versionId and name")
    if not isinstance(event_id, str) or not event_id.strip():
        raise ValueError("Rotation event requires a native event id")

    metadata = SECRETS.describe_secret(SecretId=SECRET_ARN)
    versions = metadata["VersionIdsToStages"]
    if not any("AWSCURRENT" in stages for stages in versions.values()):
        raise RuntimeError("Secret metadata has no AWSCURRENT version; retry")
    stages = versions.get(version, [])
    if "AWSCURRENT" not in stages:
        if "AWSPREVIOUS" in stages:
            LOG.info("Ignoring obsolete secret version")
            return
        raise RuntimeError("Incoming secret version is not confirmed AWSCURRENT; retry")

    now = int(time.time())
    key = {"versionKey": SECRET_ARN + "#" + version + "#" + event_id}
    owner = str(uuid.uuid4())
    claim = dict(key, state="IN_PROGRESS", owner=owner,
                 leaseUntil=now + 120, expiresAt=now + 30 * 86400)
    try:
        TABLE.put_item(
            Item=claim,
            ConditionExpression=(
                Attr("versionKey").not_exists()
                | (Attr("state").eq("IN_PROGRESS") & Attr("leaseUntil").lte(now))
            ),
        )
    except TABLE.meta.client.exceptions.ConditionalCheckFailedException:
        existing = TABLE.get_item(Key=key, ConsistentRead=True).get("Item", {})
        if existing.get("state") == "COMPLETED":
            LOG.info("Ignoring completed duplicate rotation")
            return
        raise RuntimeError("Rotation lease is active or changed; retry") from None

    ECS.update_service(cluster=os.environ["CLUSTER_NAME"],
                       service=os.environ["SERVICE_ARN"],
                       forceNewDeployment=True)
    TABLE.put_item(
        Item=dict(key, state="COMPLETED", expiresAt=now + 30 * 86400),
        ConditionExpression=(
            Attr("state").eq("IN_PROGRESS") & Attr("owner").eq(owner)
        ),
    )
    LOG.info("ECS credential reload deployment accepted")
