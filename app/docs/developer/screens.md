---
title: Screens
description: The community's memory feed and the page of one memory, how they read only what the viewer may see, the community accent colour, and the Lakeside School seeds to look around in
keywords: screens feed memory page reading Memory::Feed Memory::Reading credit accent colour theme stone serif seeds Lakeside School development sign in content warning
---

# Screens

The pages members use to read their community's memories. Posting, reflecting and every other action arrive in later slices; these pages only read.

## The feed

A community's home, `/workspaces/:slug` (`workspace_path`), is its memories feed. It lists the memories the viewer may see, newest first, twenty to a page.

The template's Overview and Projects are gone from the community's sidebar, which holds Memories and Settings. Every link and redirect that leads to `workspace_path` now lands on the feed. The Overview page itself (`WorkspacesController#show`, its activity feed) stays reachable by address at `/workspaces/:slug/overview`, so its code and specs keep working; the Projects pages keep their routes.

Inside a community the footer is one quiet line: Privacy, Contact and the copyright. About, Docs and Cookie settings stay in the footer outside communities. Every cookie the app sets is necessary (`config/initializers/biscuit.rb`), so no consent control is needed on these pages; the consent banner still shows wherever Biscuit asks for it.

- It reads `Memory.visible_to(viewer)`, then `hiding_authors_blocked_by(viewer)`: someone you blocked drops out of your feed, but an anonymous memory stays, or the block would say who wrote it. See [memory visibility](/docs/developer/memory-visibility).
- `Memory::Feed` builds each card from one page of memories: the author's own first written words and first photo the viewer may see, and how many reflections and comments the viewer may see. Every count reads through `MemoryResource.reflections_for` and `Comment.visible_to`, so a number never counts something hidden from the reader.
- A resource with a content warning shows only its label in the feed. The words and photo wait for the memory's page.
- A card says "Only you" or "Specific people" when the memory isn't shared with the whole community, so an author can tell a draft at a glance.
- A card shows its counts only when there is something to count, read as a phrase ("1 reflection, 2 comments").
- Its "Read the memory" link carries the rest of its name for a screen reader, after the visible words: who it's from, the date, and any content warning.
- A thin rule in the community's accent tops each card, so each community's feed looks its own.

## A memory's page

`/workspaces/:slug/memories/:id` shows one memory. A memory the viewer can't see answers exactly as one that doesn't exist: the redirect and "not found" message every missing record gets, so the answer never says one is there.

`Memory::Reading` loads what the page shows, all through what the viewer may see:

| On the page | Read through |
| --- | --- |
| The author's own words and photos | `MemoryResource.visible_to` |
| Reflections, each standing on its own with its comments | `MemoryResource.visible_to`, then `reflection?` |
| Comments under the memory | `Comment.visible_to` |
| Names on a resource | `Mention.visible_to`, approved, and only where `name_shown?` |

- Photos load only from `memory_photo_path`, the photo controller that asks `visible_to` on every request. See [memories](/docs/developer/memories#photos).
- A photo's date and place show only when its contributor shared them (`details_shown_to?`). The caption sits under the photo; the alt text describes it to someone who can't see it.
- A resource with a content warning is folded in a `details` element, closed until the reader opens it. No script is involved, so it works with the keyboard and a screen reader as the browser provides.
- What the viewer blocked is folded behind one line only they see, "Hidden because you blocked this person · Show", a native `details` they can open (`Memory::Reading#folded?`):
  - the whole body of a memory whose author they blocked;
  - a blocked person's reflection, with the comments under it;
  - a blocked person's comment.

  Nothing credited anonymously is ever folded, since the fold would say who wrote it. Only the viewer's own block folds: a block by the writer against the viewer already hides everything through `visible_to`.

### Credits

Every name on these pages comes from a model's `credit` (`Memory::Credit`), shown by `credit_label`: a name, "Name (former member)", "A former member" when they removed their name, or "A community member" for an anonymous memory. A page reads every credit from the community's memberships loaded once, so naming twenty people costs one query, not twenty.

## Colour and type

The direction is quiet, warm and archival, so photos and words carry the page.

- **Warm neutrals.** `_brand.css` maps the neutral tokens to Tailwind's stone family, sets the light page to a warm paper, and puts the dark page and its cards a step apart so a card lifts off the page. Every surface, border and body text colour follows, in both themes.
- **Memory text in a serif.** Memory words, reflections and page headings use `font-serif`, the system serif stack; interface text stays sans-serif. No web font is loaded.
- **A community's accent.** Each community has a hue, `primary_color` (0–360), picked on its profile. `Workspace::Accent` turns it into the two OKLCH shades the branded layout cascade reads, `--ws-primary-light` and `--ws-primary-dark`:
  - It searches for the lightest shade in the light theme, and the darkest in the dark theme, that still reads at 7.2:1 (AAA's 7:1, with room for renderers) as text on the page, on a card, on its own subtle tint, and as a fill under the text it carries.
  - It lowers chroma until the shade is in sRGB, so what renders is what was measured, never a browser's gamut mapping.
  - Hues differ in perceived lightness, which is why a fixed lightness failed AAA for greens and yellow-greens. `spec/models/workspace/accent_spec.rb` checks every hue, in both themes.
  - It measures against the surfaces `_brand.css` paints (`Workspace::Accent::PAPER`, `DARK_PAGE`, `DARK_CARD`); a spec fails if the two drift apart. The focus ring is the accent itself, so it clears 3:1 wherever the text clears 7:1.

A setting screen for the hue comes with community settings.

## Looking around: the Lakeside School seeds

In development, `bin/rails db:seed` plants Lakeside School, a made-up community, from `db/seeds/lakeside.rb`. It plants once; running it again changes nothing. It never runs in test or production.

To sign in as one of them, enter their email at `/session/new` and open the link from `/letter_opener`, where development mail lands. With `AUTH_PASSWORDS=enabled` in `.env`, each also signs in by password with `Lakeside-memories-2026`.

| Person | Email | Role | Preset |
| --- | --- | --- | --- |
| Ana Ruiz | `ana@lakeside.test` | Owner | |
| Ben Okafor | `ben@lakeside.test` | Admin | |
| Cleo Park | `cleo@lakeside.test` | Member | Contributor |
| Pat Lindqvist | `pat@lakeside.test` | Member | Participant |
| Dev Mehta | `dev@lakeside.test` | Member | Reader |
| Rosa Alvarez | `rosa@lakeside.test` | Guest | |
| Sam Whitfield | `sam@lakeside.test` | Left the community | |

What they planted:

- Ana's frozen-lake memory with a photo, Ben's reflection on it, and comments under both.
- Ben's regatta photo with its date and place shared, and Cleo named on it.
- Cleo's porch memory naming Ben, and an anonymous memory with a content warning.
- Pat's letter shared with Ana alone, and Ana's private draft.
- Sam's memory, credited to a former member since Sam left.

Signing in as different people shows the rules at work: Ana sees Pat's letter and her own draft, Rosa sees nothing until a memory is opened to guests, and nobody sees who wrote the anonymous memory.

The photos are soft gradients made when the seeds run, uploaded through the same cleaning as any photo, so no image file ships with the repo.
