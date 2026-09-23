# Design Memory

## Direction

- Harness should feel focused, physical, and editorial—not like a database or settings table.
- A movement is identified by a concise user-facing name plus optional free-form setup notes.
- Default screens show only what is necessary; secondary data is opt-in.

## Movement Identity

- Equipment, attachments, grips, angles, and modifiers are not first-class UI concepts.
- Put any detail needed to repeat a movement in its name or setup notes.
- Let people create a movement immediately; AI may help normalize the name but must not interrogate them.
- Lead with one movement title and keep setup notes optional.
- Technique uses `lightbulb`; history/progress uses `chart.bar.xaxis`.
- Place secondary controls in a compact bottom-right capsule.
- Reveal one rounded surface at a time; avoid persistent section headings and dividers.

## Navigation Pattern

- A presented profile drawer owns one `NavigationStack`.
- Menu destinations push within that sheet; never dismiss one sheet just to present the next screen.
- Deeper selections continue pushing, and Back unwinds one level at a time.
- Use plain destination names such as “Exercises”; avoid redundant taxonomy labels in navigation chrome.

## Active Workout Pattern

- Keep the primary logging surface at the bottom of the screen.
- The whole movement card is horizontally swipeable; controls inside it remain directly interactive.
- Never restore the removed top-attached workout layout or duplicate the movement title in a separate carousel.

## Visual System

- OLED black canvas, near-black surfaces, white hierarchy, Harness orange for active/editable emphasis.
- Cormorant Garamond for the movement sentence; SF Pro for controls and supporting data.
- Use an 8-point spacing rhythm and 44-point minimum touch targets.
- Prefer surface shifts over shadows; reserve borders for subtle control containment.
