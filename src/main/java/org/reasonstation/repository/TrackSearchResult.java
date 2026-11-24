package org.reasonstation.repository;

import java.time.Instant;

public record TrackSearchResult(
        Long trackid,
        String artistAlias,
        String trackName,
        String musicStyle,
        String filename,
        Long filesize,
        Instant dateUploaded,
        Double averageTrackRating,
        long downloadCount,
        String audioLink,
        String programVersion,
        String imageUri,
        String audioUri,
        Long audioFilesize,
        String vstsUsed) {
}
