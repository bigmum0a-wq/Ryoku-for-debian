.pragma library

// UpdatesPage as data. Generated from the page it replaces.
// Descriptions are written by hand; the inventory carries engineering
// notes, which are not user copy.

var rows = [
    {
        "tab": "",
        "group": "AUTOMATIC CHECKS",
        "key": "update_interval",
        "label": "Automatic checks",
        "desc": "How often the hub checks for updates; off is manual only",
        "ctl": "seg",
        "src": "hub.toml), TOML table [ui], field update_interval",
        "opts": [
            "off",
            "hourly",
            "daily",
            "weekly"
        ]
    },
    {
        "tab": "",
        "group": "UPDATE NOTIFICATIONS",
        "key": "update_notifications",
        "label": "Update notifications",
        "desc": "Filter the update indicator by Ryoku or system packages; APT updates both together, so Both is fixed",
        "ctl": "seg",
        "src": "hub.toml), TOML table [ui], field update_notifications",
        "opts": ["ryoku", "system", "both"]
    },
    {
        "tab": "",
        "group": "UPDATE NOW",
        "key": "update_system",
        "label": "Include system packages",
        "desc": "On Arch, Void and Fedora this includes system packages; on APT, Ryoku and system packages update together automatically",
        "ctl": "sw",
        "src": "hub.toml), TOML table [ui], field update_system"
    }
];
