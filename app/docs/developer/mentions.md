---
title: Mentions
description: How people are mentioned on a memory's resources — the three states, the mention setting, who may mention and remove, when a name reads as unnamed, and how a mention grants sight of a memory
keywords: mention mentions mentioned pending approved unnamed typed name consent mention setting approve okay lapse 14 days visibility anonymous block people
---

# Mentions

A mention links one person, or a typed name, to one resource: one photo or written reflection inside a memory ([Memories](memories)). It only ever decides whether a name shows; it never hides or changes the resource. Naming someone in a reflection's words is not a mention. Keywords and context ("Spring Musical", "1998") are [tags](tags), a separate thing that needs no consent and grants nothing.

## States

| State | Name shown? | How it gets there |
| --- | --- | --- |
| `pending` | No | The mentioned person approves their mentions (`mention_setting: "approve"`, the default) |
| `approved` | Yes | They approve it, they're okay appearing (`mention_setting: "okay"`), they mentioned themselves, or it's a typed name |
| `unnamed` | No, "unnamed" | They remove their name, or a pending mention goes 14 days unanswered |

`MemoryResource#mention(by:, person: nil, name: nil)` creates a mention in the right opening state and returns it, persisted or carrying its errors. A typed name, a mention of yourself, or a mention of someone whose `mention_setting` is `"okay"` starts approved; anyone else's starts pending. Each member sets `mention_setting` per community: `"approve"` (the default, approve each mention first) or `"okay"` (appear without asking). The mentioned person moves it with `approve!`, `unname!` and `restore!`, with no say from the author.

`Mention#name_shown?` is the one answer to "show the name?". It is true when the mention is approved and there is no block, in that community or everywhere, between the person mentioned and either:

- whoever mentioned them;
- the memory's author.

A block keeps two people apart, so neither has the other named on their memory, however the mention got there.

`Mention.lapse_overdue(now:)` turns pending mentions past their 14 days unnamed, and `MentionLapseSweepJob` calls it daily. A pending mention on a memory that is still private to its author has no expiry: the clock starts when the memory is first shared, which belongs to the sharing verb.

Typed names are encrypted at rest and grant nothing.

## What a mention refuses

- Anonymous memories carry no mentions, and a memory with mentions can't be made anonymous afterwards.
- A mentioned account must be a current member of the community; anyone else is a typed name.
- A person and a typed name together, or neither.
- Mentioning across a block between the two of them, either way. It gives the same answer as for a non-member (`:not_mentionable`), so a failed mention can't tell its maker they were blocked.
- The same person twice on one resource.

## Who may mention, change and remove

`MentionPolicy`:

- **Mention:** open by default, within what each member's preset allows: anyone who can see the memory and whose preset allows it (`may_tag?`: one permission, named for tagging, covers both mentions and tags; readers and guests have neither), in the memory's own community. When the author limits it (`tag_rule: "author"`, which covers mentions and tags alike), only the author. Only the author may mention someone who can't already see the memory, because that widens its audience.
- **Approve, remove my name, restore:** only the mentioned person.
- **Delete:** whoever added it, and the memory's author, as current members acting from inside that community.

Because `Mention` has no `workspace_id`, `ApplicationPolicy`'s cross-workspace guard can't check it, so the policy verifies that the memory's community matches the current one itself.

## Mentions and who can see the memory

A member the author mentioned sees the memory, through a grant in `Memory.visible_to` ([Memory Visibility](memory-visibility)). Any state grants sight, pending and unnamed included. It holds only while the memory is shared beyond its author, like being named: withdrawing to "only me" hides it from the people mentioned too. Removing the mention removes the sight, because the grant is derived from the mention itself. A block still beats it.

Only the author's mentions grant sight. Anyone else can only mention people who can already see the memory, so their mentions add nothing; and if they granted sight, a mention made while a memory was shared with the community would hold it open after the author narrowed it.

Reads of mentions go through `Mention.visible_to(user)`, which keeps mentions on resources the viewer can't see out of lists such as My mentions: mentions on memories they can't see, and on resources moderation hid or they hid for themselves ([Moderation](moderation)). The read guard covers `Mention` and `mentions` too. It filters by resource, not by state, so pending and unnamed mentions come back with their rows: anything that shows a name asks `name_shown?`.

Finding memories by the people mentioned in them is in [Tags](tags#finding-memories).

Not built yet: the record that stops anyone but the author re-mentioning a person the author removed, the change history, and notices and digests.
