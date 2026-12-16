# Text measurement for host scenes

A third party `HostScene` can retain `window.textMeasurement` from the
`HostRuntime.openWindow` scene factory. The service is available before the
scene's first update and uses the window compositor's `SilicaTextEngine`.
The same service is available for popups and snapshots. Call it on the main actor.
Its public protocol and result types live in `CacaoRender`; clients do not need
access to CacaoCompositor internals.

```swift
import CacaoHost
import CacaoRender

// Inside your scene, after receiving window.textMeasurement:
let geometry = measurement.measure(resolvedText, in: ProposedViewSize(textFrame.size))
let caret = geometry.caretRect(for: scalarOffset)
let clickedOffset = geometry.offset(nearest: CGPoint(
    x: mouse.x - textFrame.minX,
    y: mouse.y - textFrame.minY
))
```

Use the exact `ResolvedText` and rectangle size used for drawing. Positions are
in points relative to that rectangle's top-left, including text alignment.
Each line exposes its frame, its baseline, the range of scalars it shows, its
boundary x positions, and its clusters: what is selected as a whole, with its
edges and its direction.

`selectionRects(for:)` gives the rectangles of a range of offsets. Translate them
by the text frame's origin before drawing them. A line has more than one where
text of both directions is selected in part, so don't build them from boundary
positions. A selected line break with no selected text before it on its line has
a rectangle without width, which a client can widen to show it.

Empty text has one insertion position; supply an empty run with the intended
font to obtain its caret height.

Offsets count **Unicode scalars**, starting at zero, in the concatenation of
all runs. They do not count UTF-8 bytes, UTF-16 units, or Swift `Character`s.
The current renderer draws a glyph for each scalar, without cluster shaping or
bidirectional layout, so each scalar is a cluster that runs from left to right.
Text inside a combining sequence can therefore have an insertion position. A
client that edits graphemes should constrain its own selection offsets to
grapheme boundaries.

For Graphite's MacRoman selections, decode the original bytes without Unicode
normalization. Convert a byte offset by decoding the byte prefix and counting
its scalars, for example:

```swift
let prefix = String(data: bytes.prefix(byteOffset), encoding: .macOSRoman)
let scalarOffset = prefix?.unicodeScalars.count
```

For the inverse, build a table of cumulative scalar counts for decoded byte
prefixes and look up the measured offset. Keep this mapping with the source
bytes; do not assume Unicode offsets equal UTF-8 or UTF-16 offsets. Encoding
arbitrary Unicode back to MacRoman may fail and is a client policy decision.

At soft wraps, an offset can have a position on both lines. `caretRect(for:)`
chooses the later line; a client needing upstream affinity can find the line by
the lines' ranges, as Cacao's own text fields do. Newline offsets and spaces
discarded at word wraps lie at line ends. Hit testing first chooses the nearest
line vertically, then the nearer edge of the text at that x; it clamps outside
points and breaks ties toward the earlier line or the text drawn first.

Measurement follows wrapping, font scaling, alignment, height limits and
truncation used for drawing. Hidden text has no insertion geometry, except
for the source offsets at the edges of an ellipsis. Caret lookup returns `nil`
for unrepresented offsets. Editable clients should normally remove line and
height limits so all source text remains available.
