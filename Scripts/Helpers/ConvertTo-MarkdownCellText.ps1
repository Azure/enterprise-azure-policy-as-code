function ConvertTo-MarkdownCellText {
    [CmdletBinding()]
    param (
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Text
    )

    # Puts the text on one line and escapes "|", which ends a table cell, and "<" and ">", which Markdown renderers
    # read as HTML (a description mentioning "<resource name>" would otherwise lose those words)
    return $Text -replace "\r\n|\n|\r", " " -replace '\|', '\|' -replace '<', '&lt;' -replace '>', '&gt;'
}
