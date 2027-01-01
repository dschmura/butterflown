---
title: Mentions
description: How people are mentioned on a memory's resources — the three states, the mention setting, who may mention and remove, when a name reads as unnamed, and how a mention grants sight of a memory
keywords: mention mentions mentioned pending approved unnamed typed name consent mention setting approve okay lapse 14 days visibility anonymous block people
---

# Mentions

A mention links one person, or a typed name, to one resource: one photo, file or written reflection inside a memory ([Memories](memories)). It only ever decides whether a name shows; it never hides or changes the resource. Naming someone in a reflection's words is not a mention. Keywords and context ("Spring Musical", "1998") are [tags](tags), a separate thing that needs no consent and grants nothing.

## States

| State | Name shown? | How it gets there |
| --- | --- | --- |
| `pending` | No | The mentioned person approves their mentions (`mention_setting: "approve"`, the default) |
| `approved` | Yes | They approve it, they're okay appearing (`mention_setting: "okay"`), they mentioned themselves, or it's a typed name |
| `unnamed` | No, "unnamed" | They remove their name, or a pending mention goes 14 days unanswered |

`MemoryResource#mention(by:, person: nil, name: nil)` creates a mention in the right opening state and returns it, persisted or carrying its errors. A typed name, a mention of yourself, or a mention of someone whose `mention_setting` is `"okay"` starts approved; anyone else's starts pending. A mention of someone who blocked whoever is mentioning them (in that community, or everywhere) starts unnamed, with nothing for them to answer, so the mention saves like any other and never tells its maker about the block. Each member sets `mention_setting` per community: `"approve"` (the default, approve each mention first) or `"okay"` (appear without asking). A photo put in place of another on the memory's form takes over its mentions (`MemoryResource::Photo`): someone who had approved theirs is asked again, as if newly mentioned, since they agreed to a different picture; a name taken off stays off. The mentioned person moves it with `approve!`, `unname!` and `restore!`, with no say from the author.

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
- Mentioning someone you blocked. It gives the same answer as for a non-member (`:not_mentionable`). The other way round is not refused: see the opening states above.
- The same person twice on one resource.

## Who may mention, change and remove

`MentionPolicy`:

- **Mention:** never on an anonymous memory, and nobody adds or takes one off in an archived community, which is read-only (the person mentioned still answers theirs). Otherwise open by default, within what each member's preset allows: anyone who can see the memory and whose preset allows it (`may_tag?`: one permission, named for tagging, covers both mentions and tags; readers and guests have neither), in the memory's own community. When the author limits it (`tag_rule: "author"`, which covers mentions and tags alike), only the author. Only the author may mention someone who can't already see the memory, because that widens its audience.
- **Approve, remove my name, restore:** only the mentioned person.
- **Delete:** whoever added it, and the memory's author, as current members acting from inside that community.

Because `Mention` has no `workspace_id`, `ApplicationPolicy`'s cross-workspace guard can't check it, so the policy verifies that the memory's community matches the current one itself.

## Mentions and who can see the memory

A member the author mentioned sees the memory, through a grant in `Memory.visible_to` ([Memory Visibility](memory-visibility)). Any state grants sight, pending and unnamed included. It holds only while the memory is shared beyond its author, like being named: withdrawing to "only me" hides it from the people mentioned too. Removing the mention removes the sight, because the grant is derived from the mention itself. A block still beats it.

Only the author's mentions grant sight. Anyone else can only mention people who can already see the memory, so their mentions add nothing; and if they granted sight, a mention made while a memory was shared with the community would hold it open after the author narrowed it.

The mentioned person's own mentions come through `Mention.of(user)`: every mention of them they can still answer, counting a memory they hid for themselves (hiding it must not let a mention lapse unseen), and none in a community whose joining steps they haven't finished, whose pages wait for those steps. A mention made by someone with a block between them, either way, in that community or everywhere, isn't among them: its name is off already, and a block keeps that person out of everything they read. A pending one among them still lapses after its 14 days, into unnamed: `lapse_overdue` writes the state and nothing else, so nobody is named or told. `Mention.awaiting_answer_from(user)` is its pending ones.

Reads of mentions go through `Mention.visible_to(user)`, which keeps mentions on resources the viewer can't see out of lists such as My mentions: mentions on memories they can't see, and on resources moderation hid or they hid for themselves ([Moderation](moderation)). The read guard covers `Mention` and `mentions` too. It filters by resource, not by state, so pending and unnamed mentions come back with their rows: anything that shows a name asks `name_shown?`.

Finding memories by the people mentioned in them is in [Tags](tags#finding-memories).

## Screens

- **People in a memory** (`/memories/:id/mentions`, "Name someone who was there" in the memory's actions, and in each reflection's with `?part=` set to it). `Memory::People` says what the page shows. Each part the viewer can see (the author's words and photos, and the reflection it was opened from) lists its mentions: a name that shows (`name_shown?`), for everyone; otherwise only the person mentioned ("you", with a link to answer), whoever added it ("added by you; their name isn't showing") and the author, who sees the word "Someone" in place of the name and may take it off, the same words whether it waits for an answer, was declined or a block keeps the name off. "Remove" goes with `MentionPolicy#destroy?`.
- **Mentioning someone:** a part, when there is more than one; a person, from a list with a "Find a person" search ([Screens](screens#sharing-a-memory)); or a typed name for someone who isn't a member. The author is offered themselves first and every member less anyone they blocked; anyone else only the people who can already see the memory, since only the author widens its audience. A typed name that is a current member's (`Memory::People#member_named`, any case or spacing) is refused with that member chosen in the list instead, so a mention of them asks their consent. Choosing no one and typing no name is refused in a plain line, and so is choosing a person and typing a name at once. A person is taken only from the list offered: any other id, of a non-member, of someone who can't see the memory or of an account that doesn't exist, reads "That person can't be mentioned here", the same words the model's refusal gets, so the form can't be used to learn who sees the memory or which accounts exist. The confirmation that the notice gives follows the person's own setting ("Their name shows once they approve it" unless they're okay appearing), never the state, which a block they made sets to unnamed. Mentioning is limited to 30 in three minutes a person (`MENTIONS_AT_A_TIME`). A typed name is up to 100 characters.
- **Who was there**, on the memory's own form (`Memory::WhoWasThere`, `_who_was_there.html.erb`), names people while writing: "I was there" for the author, ticked until they say not, the members to tick, and one line for anyone else, with commas between the names. Each is an ordinary mention by the author, on their words, or on their first photo when there are none, so consent, blocks and sight work as above.
  - "I was there" (`memories.author_was_there`) makes no mention: it only decides whether the author heads the list on the memory's page, which still waits for someone to be named. Unticking it takes off any mention they made of themselves on the People page; one they make there afterwards stays through later saves. Their own name, typed, is refused with a pointer to the box.
  - It shows the author's own mentions anywhere on the memory. Unticking someone takes those off; the rest keep the answer they have. What others mentioned stays, and so does someone the form can't offer, who left or whom the author blocked since.
  - Someone another member mentioned on that part already becomes the author's mention, with the answer it has. When the part a name was on is removed, the name moves to one that stays, with its answer.
  - The line under "Who can see it" says who a name adds to the audience, in place of the question below, so the author isn't asked again.
  - A typed name that is a member's is refused, as on the People page. A save adds up to 30 names (`NAMES_AT_A_TIME`).
  - An anonymous memory names nobody: the form says so, and the names are not sent. `MemoryPolicy#name_people?` decides who is offered it, by the same preset permission as mentioning.
- **Asked first:** when the author mentions someone who can't see a shared memory yet, a page (`new`) asks "Mention Cleo Park?" and says it lets them see it, before anything is saved. On a memory still "Only me", the page says the people mentioned won't be told, or see it, until it is shared.
- **Your mentions** (`/mentions`, linked from "Mentions" on Your memories): `Mention.of(user)` by state, "Waiting for your answer", "Showing your name", "Your name is off", with Approve, Take my name off and Put my name back (`MentionPolicy#update?`). Someone else's mention is not found, like one that doesn't exist. A mention on something they hid for themselves keeps its words out of the list and still waits for an answer.
- **Mention settings** (`/settings/mention_settings/edit`, in account Settings, linked from the joining step's "You can change this later"): "Approve my mentions" or "Okay appearing", for each community they belong to.
- **Logs:** the person chosen and a typed name are filtered parameters (`:mentioned_user_id`, `:typed_name`, `:who_ids`, `:who_others`).

Not built yet: the record that stops anyone but the author re-mentioning a person the author removed, the change history, and notices and digests.
