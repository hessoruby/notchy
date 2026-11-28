pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.services

/**
 * Synced lyrics for the active MPRIS track, fetched from lrclib.net.
 * Only the track's title, artist, album and duration are sent.
 * Fetching starts only once something asks for lyrics (`wanted`).
 */
Singleton {
    id: root

    property bool wanted: false
    // The island's closed pill also shows the current line while music plays.
    property bool pillWanted: false
    readonly property var player: MprisController.activePlayer
    readonly property string title: player?.trackTitle ?? ""
    readonly property string artist: player?.trackArtist ?? ""
    readonly property string album: player?.trackAlbum ?? ""
    readonly property real length: player?.length ?? 0

    property string status: "idle" // idle | loading | ready | plain | missing | error
    property var lines: [] // [{ time: seconds, text }]
    property string plainText: ""
    property int currentIndex: -1
    property string loadedKey: ""

    readonly property string trackKey: `${artist}\u0001${title}`

    function parseLrc(lrc) {
        const out = [];
        const re = /^\[(\d+):(\d+(?:\.\d+)?)\](.*)$/;
        for (const raw of lrc.split("\n")) {
            const m = raw.trim().match(re);
            if (!m) continue;
            out.push({ time: parseInt(m[1]) * 60 + parseFloat(m[2]), text: m[3].trim() });
        }
        return out.sort((a, b) => a.time - b.time);
    }

    function fetch() {
        if ((!wanted && !pillWanted) || title.length === 0) return;
        if (loadedKey === trackKey && status !== "error") return;
        loadedKey = trackKey;
        lines = [];
        plainText = "";
        currentIndex = -1;
        status = "loading";

        const params = [
            `track_name=${encodeURIComponent(title)}`,
            `artist_name=${encodeURIComponent(artist)}`
        ];
        if (album.length > 0) params.push(`album_name=${encodeURIComponent(album)}`);
        if (length > 0) params.push(`duration=${Math.round(length)}`);
        const requestKey = trackKey;
        const xhr = new XMLHttpRequest();
        xhr.open("GET", `https://lrclib.net/api/get?${params.join("&")}`);
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            if (requestKey !== root.trackKey) return; // track changed mid-flight
            if (xhr.status === 404) { root.status = "missing"; return; }
            if (xhr.status !== 200) { root.status = "error"; return; }
            try {
                const data = JSON.parse(xhr.responseText);
                if (data.syncedLyrics) {
                    root.lines = root.parseLrc(data.syncedLyrics);
                    root.status = root.lines.length > 0 ? "ready" : "missing";
                } else if (data.plainLyrics) {
                    root.plainText = data.plainLyrics;
                    root.status = "plain";
                } else {
                    root.status = "missing";
                }
            } catch (e) {
                root.status = "error";
            }
        };
        xhr.send();
    }

    function updatePosition(position) {
        if (status !== "ready") { currentIndex = -1; return; }
        let idx = -1;
        for (let i = 0; i < lines.length; i++) {
            if (lines[i].time <= position + 0.15) idx = i;
            else break;
        }
        if (idx !== currentIndex) currentIndex = idx;
    }

    onTrackKeyChanged: fetchDebounce.restart()
    onWantedChanged: if (wanted) fetchDebounce.restart()
    onPillWantedChanged: if (pillWanted) fetchDebounce.restart()

    // Players often publish title and artist in separate updates; wait for both.
    Timer {
        id: fetchDebounce
        interval: 400
        onTriggered: root.fetch()
    }
}
