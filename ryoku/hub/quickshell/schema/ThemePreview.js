.pragma library

function readableInk(surface, preferred, fallback) {
    var bg = String(surface || "").match(/^#?([0-9a-fA-F]{6})$/);
    var fg = String(preferred || "").match(/^#?([0-9a-fA-F]{6})$/);
    if (!bg || !fg)
        return preferred || fallback || "#cdc4ba";

    function luminance(hex) {
        var channels = [0, 2, 4].map(function(i) {
            var c = parseInt(hex.slice(i, i + 2), 16) / 255;
            return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
        });
        return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2];
    }

    var bgLuma = luminance(bg[1]);
    var fgLuma = luminance(fg[1]);
    var contrast = (Math.max(bgLuma, fgLuma) + 0.05) / (Math.min(bgLuma, fgLuma) + 0.05);
    if (contrast >= 4.5)
        return preferred;
    var blackContrast = (bgLuma + 0.05) / 0.05;
    var whiteContrast = 1.05 / (bgLuma + 0.05);
    return blackContrast >= whiteContrast ? "#111111" : "#ffffff";
}
