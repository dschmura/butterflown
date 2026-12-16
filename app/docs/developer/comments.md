---
title: Comments
description: Comments under a memory or a reflection — what they go on, who may comment, change and take one down, who sees them, blocks, withdrawal, anonymous credit, and flags
keywords: comment comments reflection perspective discussion comment rule block collapsed withdrawn anonymous flag hide
---

# Comments

A comment is a lightweight acknowledgement: "Oh wow, I didn't know that", "Cool memory", "Do you remember Coach Ellery?". A [reflection](memories#reflections) is a branch of the memory that stands on its own; a comment is a remark under something.

## What a comment goes on

`Comment` sits under a memory, or under a reflection on it: someone else's written reflection (`MemoryResource#reflection?`). It doesn't go on the author's own resource, which is part of the memory itself, or on a photo. Its words are written in the same Lexxy editor as a memory's and kept the same way (`WrittenWords`): encrypted rich text holding only the writer's own images, PDFs and audio, served only to people who can see the comment or an admin reviewing a flag on it ([Words](/docs/developer/memories#words)). Up to 2,000 characters, counted on the words alone. `body` reads the plain words, without the files' names, for anywhere a comment is excerpted; a plain `body` given by the seeds becomes the words. `db/migrate/20261206120000_move_comment_words_into_rich_text.rb` moved the old plain bodies into rich text and dropped the column; down puts them back as plain text, formatting flattened and files dropped. Every comment keeps its `memory_id`, taken from what it is on and never from an assigned one, so it goes with its memory, and a comment on a reflection goes with that reflection too. While moderation has the whole memory hidden, nothing can be added under it, comments included (the model refuses it, and so does the policy).

## Who may comment, change and take one down

`CommentPolicy`:

- **Comment:** anyone who can see what they are commenting on, whose preset allows it (`may_comment?`: readers and guests can't), in the memory's own community, in their own name. When the author limits comments (`comment_rule: "author"`), only the author. A reflection's writer who blocked someone closes their reflection to that person's comments, as a memory's author does by blocking.
- **Change it:** only its writer.
- **Take it down:** its writer, the memory's author, or, under a reflection, that reflection's writer: each keeps their own space. A reflection's writer takes down only comments under their own reflection, and changes none.

Changing and taking down need a current member of the memory's community (a membership that is kept: not left or removed), acting from inside it.

## Who sees a comment

`Comment.visible_to(user)` is the one read. Anyone who can see a memory sees its comments, readers and guests included; their presets only stop them writing one.

- **Only with its memory.** A comment is seen only while its memory is, so withdrawing the memory hides its comments from everyone, commenters included, and sharing it again brings them back. A comment on a reflection also needs the reflection in sight, and still the memory: a reflection's writer who keeps their reflection after a withdrawal doesn't keep the comments under it.
- **Blocks.** Someone's comments are hidden from a person they blocked ("B can't see A's discussion"). For a person who blocked the writer, the comments are shown but collapsed: `collapsed_for?(viewer)`, which the memory page reads through `Memory::Reading#folded?` with the same rule (see [screens](/docs/developer/screens)). Never on an anonymous memory's own author's comments: collapsing those for the person who blocked them would say who wrote them, so they read like anyone's.
- **Removal for cause.** The comments of someone an admin removed for cause ([Leaving](leaving#removal-for-cause)) are hidden, like their memories, unless they are credited anonymously.
- **Moderation.** A comment hidden by a flag is out of everyone's sight but its writer's.

`Comment#credit` credits an anonymous memory's own author anonymously, on the memory or under a reflection on it, and everyone else by name, through `Memory::Credit` like resources: a writer who left reads as a former member, without their name if they removed it, and a deleted account keeps its tombstone's credit. Comments are shared content, so they stay when their writer goes.

## Flags

Any member who can see a comment can flag it, except its writer ([Moderation](moderation#flags)). An urgent hide hides that comment only. Answered `removed` it stays hidden; answered `changed` or `kept` it comes back unless another open flag still hides it. A flag on a comment keeps who wrote it and is routed like any flag, around an admin with a block involving them.

The screens are in [screens](/docs/developer/screens#taking-part). Not built yet: the daily digest of new comments, and removal requests on comments.
