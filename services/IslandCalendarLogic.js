// Pure local-date and reminder rules, shared by QML and the regression tests.
function sameDay(a, b) {
    return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth()
        && a.getDate() === b.getDate();
}
function validReminder(value) {
    return [-1, 0, 5, 15, 30, 60].indexOf(value) !== -1;
}
function createEvent(date, title, timeText, reminderMinutes, now, id) {
    if (!(date instanceof Date) || !isFinite(date.getTime()))
        throw new Error("Choose a valid date.");
    title = String(title).trim();
    if (!title || title.length > 200)
        throw new Error("Enter an event name of 1–200 characters.");
    if (!/^([01]\d|2[0-3]):[0-5]\d$/.test(timeText))
        throw new Error("Enter a time in 24-hour format, such as 14:30.");
    if (!validReminder(reminderMinutes))
        throw new Error("Choose a reminder time.");
    var parts = timeText.split(":");
    var start = new Date(date.getFullYear(), date.getMonth(), date.getDate(), Number(parts[0]), Number(parts[1]));
    if (start.getHours() !== Number(parts[0]) || start.getMinutes() !== Number(parts[1]))
        throw new Error("That local time does not exist because the clocks change. Choose another time.");
    if (start.getTime() <= now)
        throw new Error("Choose a time in the future.");
    return {id: id, title: title, start: start.getTime(), reminderMinutes: reminderMinutes, notified: false};
}
function parseEvents(text) {
    var parsed = JSON.parse(text);
    if (!Array.isArray(parsed)) throw new Error("Expected an event list.");
    var ids = {};
    parsed.forEach(function(e) {
        if (!e || typeof e.id !== "string" || !e.id || ids[e.id]
                || typeof e.title !== "string" || !e.title.trim() || e.title.length > 200
                || typeof e.start !== "number" || !isFinite(e.start) || !isFinite(new Date(e.start).getTime())
                || !validReminder(e.reminderMinutes) || typeof e.notified !== "boolean")
            throw new Error("Invalid event data.");
        ids[e.id] = true;
    });
    return parsed.sort(function(a, b) { return a.start - b.start; });
}
function eventsForDate(events, date) {
    return events.filter(function(e) { return sameDay(new Date(e.start), date); })
        .sort(function(a, b) { return a.start - b.start; });
}
function reminderDue(event, now) {
    return !event.notified && event.reminderMinutes >= 0
        && event.start - event.reminderMinutes * 60000 <= now
        && event.start >= now - 24 * 60 * 60000;
}
function escapeMarkup(text) {
    return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}
