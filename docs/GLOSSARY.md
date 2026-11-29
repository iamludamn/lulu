# Domain glossary

Use these terms in product discussions, issues, and AI prompts. Add a term when its meaning affects a product decision or when two terms are easy to confuse.

## Chat

| Term | Meaning |
| --- | --- |
| Chat | The conversation surface for written messages, replies, and offers. |
| Conversation | A thread of messages across multiple turns. |
| User Message | A request the user sends to Lulu. Retrying the same request represents the same message. |
| Assistant Message | A reply delivered in Chat as text, a longer Markdown reply, or a Card. |
| Acknowledgement | A short Assistant Message confirming that Lulu received the request and will work on it. |
| Final Reply | The answer or outcome that completes a request. |
| Delivery Receipt | Confirmation that the app received a specific Final Reply. |
| Dictation | Turning spoken words into text via ASR. In Chat, it fills a draft for the user to review and send; in the Note editor, it inserts directly into the Note body. |
| Voice Call | A live, spoken conversation with Lulu. Work can continue in the background while the call stays available. |

## Panel

| Term | Meaning |
| --- | --- |
| Card | A Chat message that shows a Widget or file the user can keep. |
| Offer | A Card inviting the user to keep something. It remains a proposal until the user accepts it. |
| Keep | Accepting an Offer in Chat. A Widget goes to Panel and a file goes to Gallery as an Asset. Keeping a newer revision of a Widget updates it in place. |
| Drop | Removing a kept Widget from Panel or a kept Asset from Gallery. |
| Panel | The collection of interactive Widgets the user has kept. |
| Widget | A named item on Panel, such as a Checklist, Space, or Schedule Overview. Successive revisions of the same Widget retain its identity. |
| Checklist | A Widget of individually checkable items. The user can ask Lulu to turn an earlier reply into a Checklist. On iOS, completed items hide and a finished Checklist frees a Panel slot while its checkmarks stay saved. |
| Space | An interactive Widget with its own page, preview, and saved state. A new offer is a preview of a proposed revision, and keeping it makes that revision current. |
| Space Preview | The cover shown on a Space Card before opening the page. Preview interactions are temporary. |
| Space State | Information the Space page saves for the user's future visits. |
| Space Refresh | Updating the data shown in a Space. A refresh can be requested by the user, follow a schedule, or follow a monitored source. |
| Space Monitor | A watch on a source that updates a kept Space when relevant data changes. The monitor begins when the user keeps the offer. |

## Gallery

| Term | Meaning |
| --- | --- |
| Gallery | The unified collection surface of cards the user owns or has kept, grouped by time and supporting shared pinning. A Gallery card is either a Note or an Asset. |
| Gallery Card Key | The stable identifier used to pin a card in Gallery: a lowercase Note UUID for a Note, or `asset:<name>` for an Asset. |
| Note | A Gallery card type representing a user-editable document owned by a bot, made of a title and an ordered list of typed blocks (`text`, `file`). Local-first on iOS and versioned across revisions. |
| Note Block | An ordered unit inside a Note with a stable UUID: a Markdown `text` block or a pinned-version `file` reference (`artifact://<name>@<version>`). |
| Note Revision | An immutable, sequentially numbered snapshot `(bot, id, revision)` stored in D1. Every accepted write increments `revision` through optimistic concurrency control (`baseRevision`) and is deduplicated by `requestId`. |
| Revision Conflict | A `409 revision_conflict` outcome when a Note write's `baseRevision` no longer matches the latest D1 revision. Auto-retry stops for that Note so the user can adopt the cloud revision or save local edits as a new copy. |
| Note Attachment | A file or image pasted into a Note and uploaded via `PUT /notes/attachment` to Artifact storage under `notes/<uploadId>/<filename>`, then embedded as a `file` block referencing its pinned `artifact://<name>@<version>`. Unlike an Asset, it belongs to the Note and does not appear as a standalone card in Gallery. |
| Note Dictation | Using ASR Dictation inside the Note editor to transcribe spoken words directly into the current text block at the cursor, saved and synced like normal typing. |
| Artifact | A saved file or page with one or more immutable versions (`artifact://<name>@<version>`). Both Assets and Note Attachments are backed by Artifacts. |
| Asset | A Gallery card type representing a particular Artifact version the user has kept from Chat. An HTML Asset is a finished snapshot of the page as saved. |

## Delegation and scheduling

| Term | Meaning |
| --- | --- |
| Delegate | A background assistant assigned work by the main assistant. |
| Delegate Run | One assignment to a Delegate. A new run starts with its own conversation and the context supplied with the assignment. Its outcome returns to the main assistant. |
| Resume | Continuing an existing Delegate Run with its previous conversation. |
| Sandbox Workspace | The working area for delegated commands and files. A Delegate can save an Artifact when the user needs to keep the result. |
| Scheduled Job | An instruction to act once or daily at a specified time. Each due date and time is an occurrence. |
| Scheduled Task | A Scheduled Job that starts work for Lulu to perform. |
| Alarm | A Scheduled Job that sends a reminder to the user in Chat. |
| Dispatched | The due occurrence has started a Delegate Run or entered Chat for delivery as an Alarm. |
| Schedule Overview | A Widget that lists Alarms and Scheduled Tasks. Its Offer shows a snapshot. Once kept, it shows the current schedule. |

## Memory and connections

| Term | Meaning |
| --- | --- |
| Memory | Information Lulu retains for future conversations. |
| Memory Source | Dialogue, a kept Space or Asset, or saved Space state that can inform Memory. Notes are excluded from automatic Dreaming in v1. |
| Dreaming | Background work that turns Memory Sources into published Memory. |
| Memory Resource | A published piece of Memory with a summary and references to where it came from. |
| Memory Injection | Relevant Memory selected as context for a particular user request. |
| MCP Connection | A configured connection that makes another service's capabilities available to Lulu. Some connections require the user to sign in. |
