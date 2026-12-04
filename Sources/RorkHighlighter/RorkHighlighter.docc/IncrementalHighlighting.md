# Incremental Highlighting

Keep tokenized lines across document edits.

## Open a session

Create one session for each changing document:

```swift
import RorkHighlighter

let highlighter = try Highlighter()
let source = #"{"name":"Rork"}"#
let session = try highlighter.makeSession(source, as: .json)
```

The session is an actor. It serializes edits and can safely receive them from
independent tasks.

## Apply an edit

Editor ranges use UTF-16 offsets:

```swift
let update = try await session.replaceCharacters(
    in: UTF16Range(location: 9, length: 4),
    with: "Codex"
)
```

``HighlightUpdate/snapshot`` contains the complete new state.
``HighlightUpdate/invalidatedRanges`` identifies the lines that were tokenized
again, which covers every span that changed.

``HighlightUpdate/renderingRanges`` combines the replacement with those
invalidation ranges and returns sorted, merged regions in the new document.
Incremental ``HighlightRenderer`` implementations can use that value without
handling ranges themselves.

The session keeps every line's spans and the state the line ends in. An edit
tokenizes again from the first changed line and continues until a line after
the edit ends in the same state as before. Later lines keep their spans, so
the result always matches a one-shot highlight of the same text. Opening a
block comment or a multiline string therefore invalidates every line up to its
end, while an edit inside one line usually invalidates only that line.

The session rejects ranges outside the current revision and ranges that split a
Unicode scalar. Read ``HighlightSession/currentRevision`` when coordinating
edits from a versioned text buffer.

## Track stability while streaming

Streamed documents usually end in the middle of a line. A line's spans depend
only on its own text and the lines before it, so appending source can change
only the last line, as when an opening parenthesis turns a name into a call.
``HighlightSnapshot/stableUTF16Length`` reports where that line starts. Spans
before the boundary keep their styles however the document continues.

Streaming clients can render the spans before the boundary and keep the last
line neutral until its line break arrives. The same rule holds inside embedded
code, so an open Markdown fence settles line by line.

## Choose a rendering path

Incremental highlighting does not depend on a presentation framework. A custom
pipeline can consume ``HighlightUpdate/snapshot`` and refresh
``HighlightUpdate/renderingRanges`` directly. Implement ``HighlightRenderer``
when that behavior should become a reusable backend.

Read <doc:RenderingBackends> for the low-level renderer contract. Read
<doc:TextKitIntegration> when an editable UIKit or AppKit view owns the
destination storage.
