package org.reasonstation.util;

import java.util.regex.Pattern;

public final class TextPatterns {
    public static final Pattern DESCRIPTION_PATTERN =
            Pattern.compile("[A-Za-z0-9()\\[\\]_.'+\\- ]+");
    public static final Pattern VSTS_USED_PATTERN =
            Pattern.compile("[A-Za-z0-9()\\[\\]_.'+,\\- \\r\\n]+");

    private TextPatterns() {
    }
}
