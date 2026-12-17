---
title: Embeds
description: How a pasted YouTube, Vimeo or SoundCloud link becomes a titled stand-in that loads nothing from the provider until a reader opens its player
keywords: embed embeds youtube vimeo soundcloud oembed iframe player frame-src content security policy privacy referrer lexxy insert-link stand-in thumbnail provider
---

# Embeds

A link to a YouTube or Vimeo video, or a SoundCloud track or set, pasted alone in the document editor becomes an embed. Readers see its title and thumbnail, kept by the app. Their browser asks the provider for nothing until they open the player.

A link typed by hand, or pasted with other text, stays a link.

## What happens

1. The editor's `lexxy:insert-link` event reaches `embed_links_controller.js`. A link on a provider's host is posted to `POST /workspaces/:workspace_slug/projects/:project_slug/embeds`.
2. `Embed::Provider.media_in` reads the provider and the media's key from the address, and nothing else. The app builds every later address from those two, so tracking parameters, and anything else in what was pasted, are gone.
3. `Embed.from_address` makes an `Embed` nobody holds, and `Embed::FetchJob` asks the provider for the title and thumbnail. The editor puts the embed where the link was and says so; undo brings the link back.
4. Saving the document claims the embed (`HoldsEmbeds`, part of `WritesRichTextFiles`). One nobody claims is swept after `sweep_after`, as an abandoned upload is.

## Who sees one

Whoever sees the document that holds it. `Embed#visible_to?` asks the holder's `embed_visible_to?`, which answers as it does for the holder's stored files. Before it is claimed, only its creator sees it.

An embed pasted into other writing by someone who sees it is made again there, from its public address, so each has one holder. It spends the writer's budget of new files, as a copied file does. One the writer can't see is dropped. One the writer made in another workspace is made again too, or becomes a link where embeds are off.

## What is fetched, and from where

`Embed::Oembed` asks the provider's own oEmbed address, over https, for the title and the thumbnail's address. The thumbnail is fetched only from that provider's image host. No redirect is followed, so an answer can't send the server anywhere else. An answer may be 256 KB and a thumbnail 5 MB, and a request that stalls is given up.

- The title is kept encrypted, as plain text.
- The thumbnail is a [stored file](/docs/developer/stored-files) in the embed's `thumbnail` slot, cleaned and served as any image is. It has no uploader, so nobody can download its original.
- The HTML the provider sends is never used.

| State | Meaning |
|-------|---------|
| `waiting` | Not answered yet. Readers see "From YouTube" and can open the player. |
| `ready` | The title is known. |
| `unavailable` | The provider says it is private, gone, or may not be embedded. The title and thumbnail stay, with no player. |
| `unread` | No usable answer in five tries. Readers can still open the player. |

Saving a document asks again about an embed last checked more than a day ago. Nothing else does, so a video removed after the last save keeps its stand-in, and the player itself says the video is gone.

## The player

The stand-in is a link to `/embeds/:id`, a page of ours that holds the player. `embed_player_controller.js` loads that page's player in place of the stand-in and moves the focus to it. Without JavaScript the link opens the page.

The player is a sandboxed `<iframe>` with a title, and it is not allowed to play by itself. Vimeo is asked not to track (`dnt=1`), and YouTube's `youtube-nocookie.com` address is used. Opening a player still tells the provider the reader's IP address and browser, as any request does.

**YouTube is told the site's address, and never the page's.** Its player refuses to play without one ("Error 153"). Vimeo and SoundCloud are told nothing. YouTube also refuses a site reached by a bare IP address ("This video is unavailable"), so in development use `localhost`, not `127.0.0.1`.

`config/initializers/content_security_policy.rb` sets `frame-src` to the three players' addresses, so no other site can be framed.

## Turning embeds off

- For the app, set `embed.enabled: false` in `config/stored_files.yml`. A fork whose copy of that file has no `embed` section has embeds off, so copy the section in to turn them on.
- For one workspace, an admin clears the box under **Embeds** in the workspace's settings.

Either way a pasted link stays a link, and embeds already in a document stay.

## Adding a provider

Add it to `Embed::Provider::ALL`: its hosts, its oEmbed address, its player's origin, its image hosts, and how to read a key from an address. Match the key tightly, since it goes into addresses the app builds. `frame-src` and the editor follow from the list. Check the provider's player in a browser with `no-referrer` before settling on a policy.

## A rich-text field of your own

A model that includes `WritesRichTextFiles` already keeps embeds. For its editor, wrap the field as `_document_form.html.erb` does, with a route of its own that authorizes the writer and calls `Embed.from_address`. A reader's page needs nothing: the Action Text layout carries the player's controller.

## Accessibility

- The stand-in is one link, at least 44 px tall, named by its title and "Open the player from YouTube". Its thumbnail has empty alt text, since the title names it.
- The provider's player, its captions and its controls are the provider's. The app can't make them pass, so a video that matters needs its words in the document as well.
