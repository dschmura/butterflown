---
title: Tags
description: Keyword tags for finding memories — each community's vocabulary, tagging memories and resources, who may tag, and browsing by tag and by person within what a viewer can see
keywords: tag tags tagging keyword context vocabulary find filter browse search spring musical year place people mention
---

# Tags

A tag is a community's word for finding memories: a keyword or some context, such as "Spring Musical", "1998" or "Jones Hall". It is never a person. People on a memory are [mentions](mentions), which ask their consent and can grant sight. A tag needs no consent and never lets anyone see anything they couldn't already.

## A community's vocabulary

`Tag.named(name, community:)` is that community's tag by that name, made the first time it is used. Case and spacing don't make a second tag ("Spring Musical" and "  spring   musical " are one), and the database holds one name per community. The same word in another community is another tag. A name is up to 60 characters.

Tags are plain text, not encrypted, so they can be filtered on. They name events, places and years, not people.

## Tagging

`Memory#tag_with(name, by:)` and `MemoryResource#tag_with(name, by:)` put a tag on a memory or on one of its resources, and return the `Tagging`, persisted or carrying its errors. A tag goes on each memory or resource once, and only from that memory's own community.

- **Who may (`TaggingPolicy#create?`):** the same rule as mentioning. Anyone who can see what they are tagging, whose preset allows it (`may_tag?`), in that memory's community, in their own name. When the author limits tagging (`tag_rule: "author"`), only the author.
- **Who may take it off (`destroy?`):** whoever added it, and the memory's author.
- **Anonymous memories may carry tags.** Who added one isn't shown when it was the memory's author (`Tagging#added_by_shown?`), which would say who wrote it.
- **Reads** go through `Tagging.visible_to(user)`: only taggings on memories and resources the viewer can see. A tagging goes with its memory or resource.

## Finding memories

`Memory.browse_for(viewer, tags: [], mentioning: nil)` is always inside `Memory.visible_to(viewer)`, so a filter never surfaces a memory the viewer couldn't already see.

- **By tag:** memories carrying every tag asked for, on the memory itself or on a resource the viewer can see.
- **By person:** memories with an approved mention of that person, on a resource the viewer can see, that reads with their name: no block between them and whoever mentioned them or the memory's author ([Mentions](mentions)). A pending mention isn't found, since that would reveal it before they said yes.
- **Blocks:** across a block between the viewer and that person, either way, filtering by them finds nothing.
- **Both** combine: memories tagged "Spring Musical" that mention Cleo.
- **Nothing asked for** is everything the viewer can see.
