---
title: Tags
description: Keyword tags for finding memories — each community's vocabulary, tagging memories and resources, who may tag, and browsing by tag and by person within what a viewer can see
keywords: tag tags tagging keyword context vocabulary find filter browse search spring musical year place people mention
---

# Tags

A tag is a community's word for finding memories: a keyword or some context, such as "Spring Musical", "1998" or "Jones Hall". It is never a person. People on a memory are [mentions](mentions), which ask their consent and can grant sight. A tag needs no consent and never lets anyone see anything they couldn't already.

## A community's vocabulary

`Tag.for(name, community:)` is that community's tag by that name, or a new one built but not saved. Case, spacing and Unicode form don't make a second tag: "Spring Musical", "  spring   musical ", a non-breaking space or full-width letters, and an accent typed as a combining mark or as one letter all land on one name (NFKC, then squished and downcased). Zero-width and direction marks (Unicode format characters, `\p{Cf}`) are dropped from the name and from its comparison, so a word that looks the same is the same word. The database holds one name per community. The same word in another community is another tag. A name is up to 60 characters (`Tag::NAME_LIMIT`), counted once tidied.

Two people saving the same new word at once both end up on one tag: `tag_with` meets the database's one-name rule, finds the word the other saved, and tries once more.

Tags are plain text, not encrypted, so they can be filtered on. They name events, places and years, not people.

## Tagging

`Memory#tag_with(name, by:)` and `MemoryResource#tag_with(name, by:)` put a tag on a memory or on one of its resources, and return the `Tagging`, persisted or carrying its errors (an over-long name is an error, not an exception). A new tag is saved with its tagging, in one transaction, so a refused tagging leaves no word in the vocabulary. Any part of a memory may carry tags: the memory itself (which is where the author's own words are tagged), a reflection, a photo and a file. A later kind of part gets them through the same `Taggable`. A tag goes on each memory or resource once, whatever case it is typed in, and only from that memory's own community. A photo put in place of another on the memory's form takes over its tags.

- **Who may (`TaggingPolicy#create?`):** the same rule as mentioning. Anyone who can see what they are tagging, whose preset allows it (`may_tag?`), in that memory's community, in their own name. When the author limits tagging (`tag_rule: "author"`), only the author.
- **Who may take it off (`destroy?`):** whoever added it, and the memory's author, as current members acting from inside that community.
- **Anonymous memories may carry tags.** Who added one isn't shown when it was the memory's author (`Tagging#added_by_shown?`), which would say who wrote it.
- **Reads** go through `Tagging.visible_to(user)`: only taggings on memories and resources the viewer can see.
- **When what it is on goes:** the target is polymorphic, so no foreign key clears it. Every hard delete does instead: destroying a memory destroys its resources, and both delete their taggings; a community's tags cascade with it, and their taggings with them. A discarded memory keeps its taggings, out of every read. `Tagging#memory` answers nil when its target is gone, and `added_by_shown?` false.

## Finding memories

`Memory.browse_for(viewer, tags: [], mentioning: nil)` is always inside `Memory.visible_to(viewer)`, so a filter never surfaces a memory the viewer couldn't already see.

- **By tag:** memories carrying every tag asked for, on the memory itself or on a resource the viewer can see.
- **By person:** memories with an approved mention of that person, on a resource the viewer can see, that reads with their name: no block between them and whoever mentioned them or the memory's author ([Mentions](mentions)). A pending mention isn't found, since that would reveal it before they said yes.
- **Blocks:** across a block between the viewer and that person, either way, filtering by them finds nothing.
- **Both** combine: memories tagged "Spring Musical" that mention Cleo.
- **Nothing asked for** is everything the viewer can see.

**Counts come from browsing too.** Any count of memories for a tag or a person (a filter's "12 memories") must be counted from `browse_for`, never from `Tag#taggings.count` or a mention count: those count memories the viewer can't see, and a count alone says something about them.

## Screens

- **On a memory's page** its tags sit in the [side column](/docs/developer/screens#a-memorys-page), a reflection's under that reflection and a photo's or a file's under it (`Memory::Reading#tags_on`, through `Tagging.visible_to`), inside any fold. Each is a link to the feed filtered by it ([Browsing and search](browsing)).
- **Changing them** starts from "Add a tag" or "Change the tags" in the memory's side column, and from "Tags" under each reflection, photo and file, offered when `TaggingPolicy#create?` allows.
- **On the memory's own form** "Tags" (`_form_tags.html.erb`, `Memory::TaggedByItsAuthor`) shows the tags chosen, and opens a dialog with the tags already on it and the community's words used most that the author can see, 12 in all, to tick, and one line for any other, with commas between. It asks `MemoryPolicy#tag?`. Each word shown is sent whether ticked or not, so saving takes off only what the author unticked: a tag someone added while the form was open stays, and one someone took off isn't put back. A word too long, or more than `Tagging::PER_ITEM`, refuses the save.
- **On a photo or a file there** "Tags" is one line in its larger view (`_photo_details.html.erb`, `MemoryResource::TaggedFromTheForm`), filled in with the tags it has, commas between, and asks the same policy. What the line said when it was shown is sent beside it, so saving adds and takes off only what the author changed. A tag with a comma in it isn't in the line; the Tags page changes it. The tags save with the memory. Under the line are up to eight of the community's most used words the person can see, to press into it and out again (`tag_words_controller.js`); without script there is only the line. A photo put in place of another takes over its line, and what was typed there is done to the tags once they have moved to it. "Add what you remember" has the same line, for whoever `TaggingPolicy#create?` lets tag the memory: it holds the tags the writer put on, and someone else's stay.
- **The box in place** (`tags/box.html.erb`, `tag_box_controller.js`). Pressing it swaps an item's line of tags for a box, in the item's own Turbo Frame (`_tags_in_place.html.erb`, `tags_frame_id`): its tags with Remove, one field that suggests the community's words, Done, and "All tags", which leads to the Tags page. `TagsController` answers a frame with the box and anything else with the page, so a browser without script still gets the page.
  - Picking a suggestion adds it; so does Enter on a new word. The field empties as the word is sent and keeps the focus, so several can be typed in a row. Done adds a word still in the field. Escape puts the box away without adding it.
  - The words are loaded when the box opens, never with the memory's page. They are `Memory::Tags#choices`, less those the item has, so a word the viewer doesn't know is never suggested.
  - A refusal, the allowance included, is told under the field with the word kept.
  - The box and a word half typed stay through a refresh nobody asked for (`keeps_place_controller.js`), and so does a half-written comment after a tag is added.
  - On a memory folded behind a block, "Tags" leads to the Tags page, since the box would open out of sight.
- **The Tags page** (`/memories/:id/tags`, `Memory::Tags`) lists the tags on the memory, and on the reflection, photo or file it was opened from (`?part=`), with Remove for whoever added one and the memory's author (`TaggingPolicy#destroy?`). A photo is shown beside its tags, and the memory's own page shows all of its photos, each leading to that photo's tags; never one with a content warning or behind a block's fold (`pictured?`). The form starts on the part the page was opened from, so a tag meant for a photo doesn't land on the memory. Its form adds one tag at a time: one of the community's words, or a new one typed.
  - **The words offered** (`Memory::Tags#choices`, through `Tag.most_used_by`) are the community's tags already on something the viewer can see, the most used there first, then by name, up to `Memory::Tags::CHOICES_LIMIT` (200). `Tag.known_to` is the same set without an order or a limit. A word only on what they can't see stays unknown to them. Typing one joins it without a sign, the same as typing a new word, and so does typing a word past the 200.
  - **The first choice picks none of them** ("None. I'll type a new tag"), so nobody is stuck with a word they chose. After "not both" the page comes back with none chosen and the typed word kept, so sending again adds it. A refused form is morphed into place, and the browser keeps a clicked radio clicked; `server_choice_controller.js` puts back what the server chose.
  - **One the form wasn't offered** (another community's, or one only on what they can't see) is answered exactly as none chosen, so the answer never says where a word is.
  - The list gets a search box at any length (`workspaces/memories/_people_filter`, with the tag wording). Without script the whole list stands alone.
  - After adding or removing, focus lands on the heading of what the tag is on, and the notice names the word.
  - Adding is rate-limited, like mentioning: `TagsController::TAGS_AT_A_TIME` in three minutes. A memory, or a reflection, holds up to `Tagging::PER_ITEM` (20) tags.
  - Each row's Remove is asked of `TaggingPolicy` with the target already in hand and the viewer's membership found once, so the page asks the database the same number of questions for one tag as for many (`spec/requests/workspaces/memory_tags_spec.rb`).
- **Anonymous memories** take tags like any other, and who added one is never shown on these screens.
- **Archived and suspended communities** refuse adding and removing tags (`Workspace#accepts_new_memories?`).
