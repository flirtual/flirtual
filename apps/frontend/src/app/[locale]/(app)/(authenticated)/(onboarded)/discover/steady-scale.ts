// Motion alone animates the queue buttons: with a CSS transition on them too,
// Firefox replays each scale once Motion finishes it. The perspective stops
// Firefox from snapping the icon to whole pixels while it scales.
export const steadyScale = { transformPerspective: 1000 };
