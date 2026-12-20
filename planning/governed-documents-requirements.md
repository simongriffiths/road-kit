# road-kit Governed Documents — High-Level Requirements

Nov 18, 2026 · @Simon · Updated Dec 18, 2026

## Purpose and positioning

Governed Documents brings the existing markdown viewer and editor into road-kit. Markdown documents are held in Oracle Autonomous Database (ADB) with full version history, audit, access control, keyword search and semantic search. Authors can discuss a document with an AI model, accept the edits it proposes, generate images for it and publish a fixed version to a public website. The database owns all of these.

Governed Documents is a module, not a shared service. Any road app can add it, and no app depends on another app to hold its documents. Used on its own, the module is road-docs. Its first application is Simon's blog, written and published from a phone.

The module has three purposes:

- Give any road app a document capability it can add without depending on another app.
- Show customers a pattern they can copy: documents held in ADB beside business data, under one security model.
- Give its author a tool to write, discuss, illustrate and publish articles day to day, from a phone.

It is a reference pattern. It does not try to match Confluence or Apple Notes on editing features. Its value lies in five things those tools do not offer:

- **Content in your own database.** Documents sit in the same database as the business data. Content leaves the database only when someone who can read it sends it to an outside AI model, in a folder that allows it, and every send is audited.
- **One security model.** The same row-level rules govern documents, tracker items and business records. Search and retrieval obey them because the database enforces them.
- **Documents joined to live data.** A query can combine a document with the records it describes.
- **Agents as first-class callers.** Agents read documents and propose changes through the same governed interface as people. Every action is audited.
- **Publishing a fixed record.** Readers see a labelled revision served from the same database. Later edits cannot change it until it is deliberately republished.

This document records the idea and its functional scope. It is not a build specification. A later build spec will define the data model, API and screens. It combines the requirements of 18 and 20 November with the AI-assisted authoring and publishing input reviewed on 12 December 2026, and the review of 18 December 2026.

## Packaging

The module consists of tables, a PL/SQL package, ORDS handlers over that package, and the clients. A road app adds the module by installing it.

The package reaches its tables through synonyms or a configured schema, never through hard-coded schema names. Two apps can then share one install later by pointing at the same schema, and their trees sit side by side under different app names. Sharing is a configuration change, not a redesign.

## Users and callers

Three kinds of caller use the module. All of them go through the same governed API, and the database applies the same permissions to each.

| Caller | What it does | Examples |
| --- | --- | --- |
| People | Write, edit, read and search documents through a client | The author's own notes; a small team's wiki or knowledge base |
| Host apps | Store and retrieve their own documents through the module they installed | Tracker item descriptions, helpdesk articles |
| Agents | Search, retrieve passages for RAG (retrieval-augmented generation), and create or revise documents | Claude Code reading a design note; an agent drafting a helpdesk answer |

Agents act on behalf of a principal (a user or service identity known to road-kit). They see only what that principal may see. Their changes are recorded in the audit trail like anyone else's.

Agents reach the module by two routes:

- **REST API.** Interactive agents such as Codex or Claude Code call the same ORDS endpoints as the clients.
- **PL/SQL through database grants.** Offline batch work calls the PL/SQL package directly, using the pattern already established for road-planner.

Two rules keep the routes equivalent. The REST handlers are thin wrappers over the same PL/SQL package, so the rules cannot drift apart. The batch route sets the principal just as the JWT route does, so VPD always has an identity to filter on. The audit trail records which route each call used.

People and agents sign in through road-kit's existing JWT route; Governed Documents adds no sign-in of its own. The author signs in on the phone as a named principal. An agent such as Claude Code uses a token issued for an agent principal in the same way. The ORDS OAuth 2.0 spike paused on 18 December 2026 is not a dependency. Readers of published pages do not sign in (see Publication).

## Functional elements

The first version needs twenty-one elements. Each is kept to the simplest form that meets the need.

| Element | Requirement |
| --- | --- |
| Trees and folders | Folders nest, and an install can hold several folder trees. The root folder of each tree carries an app name. Stand-alone use has the app name "road-docs", and a host app chooses its own. Every folder and document takes its app name from its root, so the name is held in one place. Moving a folder into a tree with a different app name is an audited admin action. |
| Documents | Each document has a permanent ID and a folder, and takes its app from the folder's tree. Everything else that can change while editing is held in its revisions. The title shown in lists is the current revision's title. The body is markdown. |
| Metadata | Each revision holds its own metadata, so a published revision's title and fields never change; the working copy holds metadata too. The module defines three common fields: title, slug and summary. Each app registers a JSON schema for its own fields, and each revision holds one JSON value checked against it. The blog's fields are the publication date, categories, series, topic tags, aliases (old URLs that redirect) and the headline image, which refers to an attachment whose alt text stays on the attachment. A slug is unique among an app's published documents. If a later publication changes the slug, the old URL redirects to the new one. The publication date is set at first publication if it is empty, and can otherwise be edited, so dates carry over at migration. |
| Revisions | Every save creates a new revision holding the full text, author and time. Revisions never change. The document points to its current revision. Differences between revisions are worked out when someone views them. Restoring an old version creates a new revision. |
| Concurrent saves | A save names the revision it was based on. The database rejects it if someone has saved since. The rejected text is then kept as a conflicted copy. There is no real-time co-editing. A conflicted copy is stored in ADB beside the document, seen only by the principal whose text it holds, under the document's VPD rules. It records the revision or working-copy counter it was based on and why it was rejected. The document shows that it has conflicted copies; the owner can open one, copy text from it, or delete it. Conflicted copies never become revisions by themselves. |
| Working copies | Each principal has one working copy of a document, stored in ADB and seen only by its owner under the document's VPD rules. Autosave overwrites the working copy and creates no revision. The working copy follows the principal, not the device, so a draft started on a phone opens on a laptop. It carries a counter, and each autosave names the counter it started from; if another session has autosaved since, the autosave is rejected and its text kept as a conflicted copy. A revision is made from the working copy on an explicit save, and, if the working copy differs from the current revision, before the document is sent to an outside AI model and before a label is moved to it. The normal base-revision check applies. The owner can discard a working copy and return to the current revision. |
| Audit | The audit trail records actions and decisions: reads, saves, permission changes, deletions, and rejected or failed attempts. Reads through the public publication route are not audited; publishing actions are (see Publication). It is separate from revision history. It reuses ROAD\_AUDIT\_API. |
| Permissions | Read and write access are set per folder. A folder takes its parent's permissions unless it sets its own, and the nearest setting wins. Because nothing outside a tree inherits from its root, folder permissions also keep trees apart. The app name is a label for filtering and ownership, not a security boundary. The database enforces permissions through VPD (Virtual Private Database), moving to Deep Data Security later. The same rules cover documents, revisions, attachments and the search index. |
| Document search | Keyword search. A full search covers the current revision of every document in the caller's app. A search can name another app or one tree instead. It can also be limited to one or more labels. A revision matches if it carries any of them. Archived documents are left out unless the search asks to include them. Title and summary are searched as well as the body. Results are documents with the matching text highlighted. |
| Passage retrieval | Combined keyword and semantic search, with the same scope as document search and the same handling of archived documents. Results are passages with their document, revision and heading, ready to pass to an AI model. |
| Search index | One hybrid vector index serves both kinds of search. It covers the current revision of every document, archived ones included, and every labelled revision. It uses an embedding model held inside the database, so content never leaves ADB. |
| Links | References to other documents and to tracker items (for example RK-42) display as links. |
| Attachments | Images and files are stored in the database and referenced from the markdown. A host app such as the tracker uses the module's attachment store instead of keeping its own. |
| Deletion | Deleting a document archives and hides it by default. Archived documents stay in the search index and can still be found. Permanent removal is an admin action. It deletes the revisions and the index entries, but the audit record of the removal stays. Labels that pointed at the removed revisions remain, holding their entries for other documents. |
| Labels | A label names a set of (document, revision) pairs. Each label belongs to one app, so a "published" label in road-docs never collides with one in the tracker. Moving a label updates several documents together in one step. A revision may carry several labels. A label holds at most one revision of each document. Users can delete labels; deleting a label leaves its revisions unchanged. There are no branches. "Tag" is kept for topic tags on a document, such as a blog post's tags, which are document metadata. |
| AI providers | One PL/SQL layer offers two operations: chat, which takes messages and returns a reply, and image, which takes a prompt and returns images. Alt text uses chat. Each provider has its own package behind the layer, so adding one changes nothing else. Each app sets the provider and model for each operation. The layer turns every provider's response into one form: advice, or a proposed edit with full text. Provider credentials are database credentials, used only by the provider packages and never readable by callers. If a provider fails, the module does not try another. Whether calls are direct HTTPS or Select AI is left to the build spec. |
| Guidance | Style guides for the model and style profiles for images are ordinary documents, with revisions, permissions, search and audit. A folder setting names the default style guide and image style profile, inherited like permissions. A conversation or an image request can choose a different one. A guidance document can be marked as a copy of a file held elsewhere, such as the blog's writing guide in git. A copy is read-only in road-docs and is refreshed from its source by a script; each refresh is a new revision and is audited. The source stays the only place it is edited. |
| Image generation | A caller with write access can ask for an image for a document. The prompt is drafted by the model from the document or written by the caller, and can name a style profile. Each request is a send to an outside AI model under the folder's setting, and is audited. The request is queued and a database job calls the provider. Its state is queued, running, done, failed or unknown; unknown means the call timed out and it is not known whether an image was made. Failed and unknown requests are never retried automatically. A retry is the caller's choice and warns that an unknown request may already have been charged. Each app sets a daily request limit. A request returns one to four candidates, the number set per app. Candidates are stored in ADB, seen only by the requester under the document's VPD rules. Refining is a new request that names a candidate and describes a change. The chosen candidate becomes an attachment recording MIME type, dimensions, size, prompt, provider, model and request. The model can draft alt text, which is a send. The attachment records whether a person has reviewed the alt text, and a revision cannot be published while its headline image has unreviewed alt text. Unchosen candidates are deleted after a number of days set per app, 7 by default, and a request's candidates can be deleted at any time. The provider is asked for a web format at a fixed size; the database does not resize or convert images in the first version. |
| Publication | Each app names one public label, such as "published". Publishing moves that label onto a revision, so later draft edits cannot change what is public. The label publishes only in folders whose "may publish" setting is on; the setting is off by default and inherited like permissions. Readers are a fixed public principal that VPD lets see only revisions carrying the public label in a publishable folder. A separate read-only ORDS route with no sign-in serves those revisions and the attachments they reference, and nothing else. The markdown is rendered to HTML once, at publish time, and stored with the publication. Attachment URLs carry a version or content hash so they can be cached for a long time. Correction moves the public label to a newer revision at the same URL. Withdrawal removes the label, and the page then returns "gone". When the label moves or is removed, the database asks Cloudflare to purge the affected URLs, holding the Cloudflare credential itself. The affected URLs are the document's page, its old slugs and aliases, every list page that lists it, the feed and the sitemap. Publishing, correction, withdrawal and each purge are audited, and a failed purge can be retried. Each site supplies its own page templates, URL scheme, feed and sitemap; the blog's are part of road-docs. Templates are written in Liquid and rendered by LiquidJS in MLE, subject to feasibility check 9. Liquid is the language of Jekyll and Shopify, so agents write it well; a template cannot run JavaScript, only the filters the module registers. Templates are held in the database, and an agent can build and preview them on a Mac with Eleventy, which also renders Liquid, before uploading them. Document pages are rendered at publish time. List pages (home, category, series, archive), the feed and the sitemap are rendered on request from published data and cached by Cloudflare. Readers use the site's own URLs, such as `/:year/:month/:day/:slug/`. A Cloudflare Worker maps each public URL to the read-only ORDS route and does nothing else. The database decides every answer: the page, a redirect from an old slug or alias, "gone" or "not found". |
| Sending to outside AI models | Only a caller who can read the document may send it to an outside AI model. The caller is a person, or an agent acting for a principal. The PL/SQL package makes the call, so provider credentials stay in the database and never reach the browser. Each folder has a setting that allows sending. It is inherited like permissions, the nearest setting wins, and it is off by default. Every send is audited: who sent it, the route, the document and revision, which parts went out (document, style guide, conversation turns) with the revision of any guidance included, the provider and model, and the outcome. The audit entry holds a hash and size of what was sent, not a copy. Image prompts count as sends, whether built from the document or written by hand. Search and passage retrieval never send content out. |
| Conversations and proposed edits | A conversation belongs to one document and one principal. Only that principal sees it, and only while they can still read the document. Its messages are stored in ADB under the same VPD rules as the document. A model reply is either advice, which changes nothing, or a proposed edit. A proposed edit holds the full revised text and the revision it was based on, and is pending, accepted or rejected. Any caller with read access can make one, so an agent can suggest a change without making it. Accepting needs write access and is a normal save against the proposal's base revision. If the document has changed since, the save is rejected and the text becomes a conflicted copy. If the accepting principal's working copy has changed since the base revision, accepting still makes the new revision from the proposal; the working copy is replaced by the new revision, and the text it held is kept as a conflicted copy, so nothing typed is lost. The client warns before accepting in that case. The user can delete a conversation. Permanent removal of a document removes its conversations and proposals; archiving leaves them. Creating, accepting and rejecting a proposal are audited. |

The search index needs the same VPD policy as the documents, including its internal tables. Without that, search could return text the user is not allowed to read. This is the main security requirement in the design.

## Clients

The module has two clients. The existing native macOS editor becomes the Mac client. A React app serves the browser and installs as a PWA (Progressive Web App) on other devices.

- **Native macOS client.** The existing editor is a feature-rich Swift app. It changes to load and save documents through the API. It comes in a later increment, not the first. Until then it keeps working on local markdown files, including the Hugo blog folder.
- **Browser and PWA.** One React codebase. The PWA installs from the browser and runs in its own window. It is the first increment's client, used from a phone.
- **Consistent rendering.** The Mac client, the PWA and publication must display the same markdown the same way. The Swift app renders through `Resources/Web/render.js` in markdown-viewer (marked with extensions, highlight.js, KaTeX and Mermaid). That file is the shared renderer for all three, and feasibility check 7 tests it inside ADB. Mermaid needs a browser, so on published pages diagrams are drawn in the reader's browser and everything else is rendered at publish time. If check 7 finds a way to render Mermaid in the database, that replaces this.
- **Offline use.** Clients cache documents for reading offline and queue offline edits. On reconnection, each queued edit is saved normally. If the database rejects it as out of date, the edit becomes a conflicted copy and the rejection is audited. Search needs a connection.

Agents and host apps call the API directly and need no client.

## Feasibility check

A short check runs before the build spec, in the database chosen for the build. It proves the risky calls work there before anything is designed around them. A spending cap is set on the AI provider account before it starts. It runs in the road-docs repo (`../road-docs`), in schema ROAD_DOCS_FEAS on RoadkitDB, so road-kit holds no spike code. The plan and results go in `road-docs/planning/governed-documents-feasibility.md`, recording what ran and what happened. If a check fails, these requirements are revisited before any build.

1. An OpenAI chat call from PL/SQL, with the key held as a database credential.
2. Turning the chat reply into advice or a proposed edit, using a structured reply from the provider.
3. An image call with a large Base64 response, decoded into a BLOB in chunks and stored.
4. The image call run as a scheduler job, with a forced timeout that ends in the unknown state.
5. The stored image served through ORDS with the right MIME type and cache headers.
6. Storage measured per image and per revision, to set retention and daily limits.
7. Markdown rendered to HTML inside ADB with a JavaScript library, as used by the clients.
8. A Cloudflare cache purge called from PL/SQL, with the Cloudflare API token held as a database credential: a page fetched through Cloudflare is cached, purged, and fetched fresh.
9. LiquidJS in an MLE module renders one post page from a layout and a partial held in tables, with filters for dates and URLs, through its synchronous API and a loader that reads templates from the database.

## First increment

The first increment builds what the blog needs end to end, and nothing more. It is published at a test address chosen at build time. The Hugo site at simongriffiths.io stays live until the new path is proven.

It includes folders, documents, revisions, working copies, metadata, labels, publication, conversations and proposed edits, sending to outside AI models, the AI provider layer, guidance, image generation, attachments, VPD permissions and audit. The client is the React PWA, used from a phone, signed in through road-kit's JWT route. The blog's writing guide is a read-only copy of the git file (see Guidance). Publication serves document pages and a home page that lists them; category, series and archive pages, the feed and the sitemap come with the Hugo migration.

It leaves out keyword search, passage retrieval and the search index; links; offline use; the Swift macOS client; Hugo migration; and the open question on moving labels across folders.

It is complete when these steps pass:

1. Create and edit a draft on a phone, with autosave to the working copy.
2. Discuss it with the model and review a proposed edit.
3. Accept the proposal as a new revision.
4. Generate, refine and choose a headline image, and review its alt text.
5. Publish a fixed revision through ORDS behind Cloudflare, at the site's own URL through the Worker.
6. Edit the draft further without changing the published article.
7. Correct the published article, then withdraw it, and check each time that the page and the home page are cleared from the cache and the withdrawn page returns "gone".
8. Have Claude Code propose an edit through the REST API.

## Hugo migration

Moving simongriffiths.io from Hugo to road-docs is a later increment, after the first increment passes.

The Hugo site, as checked on 12 December 2026, has post URLs of the form `/:year/:month/:day/:slug/`, category and series pages with menus, Start Here, About, Guides and archive pages, a fieldnote layout, a custom RSS template, robots.txt and a 404 page. It holds 155 markdown files, about 70 of them posts. Topic tags are in the front matter but are not a Hugo taxonomy, so there are no tag pages. Every page sends a page view to road-blogger.

- **Field mapping.** `description` becomes the common summary field. `lastmod` comes from the published revision. `draft` means the document has no public label. `series` and `aliases` are blog metadata fields.
- **Other pages.** Start Here, About and Guides become documents, with their own URL pattern in the blog's templates.
- **Gate before switching.** Every URL the Hugo build produces must work on the new site, either at the same URL or through a redirect, checked by comparing the two URL lists. Feeds, menus, list pages and the road-blogger page view must also work.
- **One source.** At switchover the content moves into road-docs and becomes the only source.
- **Fallback.** For three months after switchover, the Hugo repo stays able to rebuild the old site, so the domain can be pointed back.

## Out of scope

The first version leaves out the following. Each item adds work without strengthening the pattern the module exists to show.

- Real-time co-editing, branches, and automatic merging of conflicting edits.
- Templates, macros and other wiki-style page features.
- A draft, review and publish workflow with approvals.
- Access lists on individual documents. Folder-level permissions come first.
- A custom chunking and embedding pipeline. The hybrid index handles chunking. Build a custom pipeline only if search results disappoint.
- Search over old revisions that carry no label.
- Search while offline.
- Search on the public publication route.
- Specs, design notes and Claude Code skills for building software. These stay in git beside the code. Writing guidance that road-docs gives its model is held in road-docs.
- Comments on documents.
- Two apps sharing one install. The packaging allows it later.

## Decisions

These questions were settled on 18 and 20 November and 12 and 18 December 2026.

| Question | Decision |
| --- | --- |
| Shared service or module | A module that any road app can add. No app depends on another to hold its documents. |
| App boundary | An install holds several folder trees. The root of each tree carries an app name, "road-docs" by default. Folders and documents take the name from their root. Folder permissions, not the app name, keep trees apart. |
| Sharing between apps | The package finds its tables through synonyms or a configured schema, so two apps can later share one install with a small change. |
| How agents connect | Both routes: the REST API for interactive agents, and PL/SQL through database grants for batch work. |
| Deletion | Archive and hide by default. Archived documents remain searchable. Permanent removal is an audited admin action. Labels survive it, and users can delete labels. |
| Autosave | Autosave writes to a private working copy, not to revisions. Revisions are made on an explicit save, before a send to an outside AI model, and before a label moves. Whether a client also saves a revision after a long idle period or on closing a document is left to the build spec. Settled 12 December 2026. |
| Feasibility check | Nine checks before the build spec, including markdown rendering inside ADB, a Cloudflare purge from PL/SQL and LiquidJS templates in MLE. A spending cap on the provider account is set first. Settled 12 December 2026; the purge check added 18 December 2026 and the template check 20 December 2026. |
| Hugo migration | A later increment. A URL comparison gates the switch. Series and aliases are blog metadata. Hugo stays able to rebuild the old site for three months after switchover. Settled 12 December 2026. |
| Clients | The Mac client stays, as a later increment. `render.js` is the shared renderer for the Mac client, the PWA and publication. Mermaid diagrams on published pages are drawn in the reader's browser. Settled 12 December 2026. |
| First increment | The blog path in eight steps, at a test address, with search, links, offline use, the Mac client and Hugo migration left for later. Settled 12 December 2026. |
| Database | The database for the feasibility check and for the published blog is chosen at build time. It must be monitored for availability and storage. Settled 12 December 2026. |
| AI providers | One layer with chat and image operations, configured per app and per operation. No automatic fallback between providers. OpenAI for both in the first version. OCI GenAI for chat is a later option that would keep chat traffic inside Oracle Cloud. Settled 12 December 2026. |
| Guidance | Style guides and image style profiles are ordinary documents, with a folder default that a conversation or image request can override. The blog's writing guide stays in git as the source until the blog migrates, then moves into road-docs; there is only ever one source. Until then road-docs holds a read-only copy, refreshed from git by a script, so conversations can use it. Its content is a separate piece of work. Settled 12 December 2026; the read-only copy added 18 December 2026. |
| Image generation | An element of the module, not a separate module. No automatic retry, and a daily request limit per app. Write access is needed to request an image. Reviewed alt text is needed before publishing. Unchosen candidates are kept 7 days by default. The provider supplies the final format and size. Settled 12 December 2026. |
| Publication | A shared publishing core in the module, with each site supplying its own templates. The blog is road-docs used on its own, not a host app, so its templates live in road-docs. HTML is rendered at publish time and stored. There is no public search in the first version. How the markdown is rendered is left to the build spec. Settled 12 December 2026. |
| Template language | Liquid, rendered by LiquidJS in MLE, subject to feasibility check 9. Chosen on 20 December 2026 over Nunjucks, Handlebars and Eta: it interprets templates rather than generating code, has a synchronous API and a pluggable loader, agents know it well, and templates cannot run JavaScript. Publishing stays inside the module, not a separate road-publish module, but is kept as its own part of the package so it can move out later if Quorate needs it. Settled 20 December 2026. |
| Public URLs | A Cloudflare Worker maps the site's own URLs to the read-only ORDS route and does nothing else. Redirects, "gone" and "not found" are decided in the database. Document pages are rendered at publish time; list pages, feed and sitemap on request, cached by Cloudflare. A purge covers the page, its old slugs and aliases, the list pages that list it, the feed and the sitemap. Settled 18 December 2026. |
| Sign-in | road-kit's existing JWT route for people and agents. No sign-in on the public route. The ORDS OAuth 2.0 spike is not a dependency. Settled 18 December 2026. |
| Conflicted copies | Stored in ADB, private to the principal whose text they hold, shown on the document, never turned into revisions automatically. Accepting a proposal over unsaved working-copy edits keeps those edits as a conflicted copy. Settled 18 December 2026. |
| Metadata | Stored with each revision, title included. Three common fields, plus one JSON value per revision checked against a schema each app registers. Old slugs redirect to new ones. Settled 12 December 2026. |
| Comments on documents | Not in the first version. |
| Conversations with a model | In the first version, as a separate element from comments. A conversation is private to one principal and one document. Proposed edits are open to any caller with read access, and accepting one needs write access. Settled 12 December 2026. |
| Folders | Nested, with permissions inherited from the parent folder. |
| Quorate | Quorate may become a host app. Its product requirements decide whether it does. The first version is designed for the blog. Settled 12 December 2026, replacing the November decision that Quorate was out of scope. |
| Drafts and releases | Named labels, with no branches. Each label belongs to one app. |
| Labels and tags | A named set of document versions is a label. "Tag" means a topic tag on a document, held as metadata. Settled 12 December 2026, renaming what was called a tag. |
| Search index under Deep Data Security | Accept whatever Oracle provides. It is outside the scope of this project. |
| Sending to outside AI models | Allowed, as a controlled act: only by a caller who can read the document, only where the folder setting allows it, and always audited. The folder setting is off by default. All image prompts count as sends. Search keeps the in-database embedding model. Settled 12 December 2026. |
| Search scope | Full search covers the current revision of every document in the caller's app. A search can name another app or one tree instead, and can be limited to one or more labels, matching revisions that carry any of them. Archived documents are included only when the search asks for them. A revision may carry several labels. A label holds at most one revision of each document. |

## Open questions

- [ ] **What carries over from the Swift editor?** The app is in the markdown-viewer folder. Checked on 12 December 2026: it renders through `render.js` in a web view, autosaves, asks which version to keep when a file changes in two places, and stores everything as `.md` files on disk. Still to check before its increment: how much of its code can move from files to the API.
- [ ] **Who may move a label across folders?** A label can span documents in folders where the user has different rights. Decide whether a move the user can only partly make fails as a whole or applies in part.

## Fit with the suite

Four suite apps can add the module. Each then gets a governed document store without building its own or depending on another app.

| App | Use of Governed Documents |
| --- | --- |
| Tracker | Long item descriptions, attachments, RK-style links between items and documents. |
| Helpdesk | Knowledge base articles. Passage retrieval helps draft answers to tickets. |
| road-planner | Plan notes linked to projects and tasks. |
| road-atlas | Feature descriptions for the feature index, linking to code held in git. |

Quorate may also add the module later. Quorate already has its own document model, built in its Build Plan 02, so adopting the module would mean moving Quorate's documents onto it. Quorate's product requirements make that choice. Until then, the first version keeps three things open for it:

- Each app can hold its own document metadata.
- Publication states are built on labels.
- Sending document content to an outside AI model is a controlled, audited action.

Folder permissions do not keep councils apart. If Quorate adopts the module, Quorate's own tenancy model must provide that separation.

The suite also gives the module its best demonstration: one question answered from a document and the live data around it, with the user's permissions enforced throughout.
