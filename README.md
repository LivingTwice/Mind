<p align="center"><img src="docs/icon.png" width="112" alt="Mind's icon: a small white m on an orange background"></p>

<h1 align="center">Mind</h1>

<p align="center"><b>A visual memory for your Mac. Offline, free, open source.</b><br>
Keep images, articles, books, albums, places and thoughts. Find them again without ever filing them.</p>

<p align="center"><a href="https://github.com/LivingTwice/Mind/releases/latest"><b>Download Mind</b></a> · <a href="README.fr.md">Lire en français</a> · <a href="docs/guide.md">Full guide (French)</a></p>

<p align="center">
  <img src="docs/screenshots/library.webp" alt="Mind's library: a search field above a wall of cards, with a vinyl record, a mountain photo, a poem, a book, a film poster, a palette and a to-do note">
</p>
<p align="center"><sub>Every kind of content becomes an object of its own: a record in its sleeve, a bound book, a poster, a palette. When there is no cover, Mind draws one.</sub></p>

> **For now, the interface is in French only.** Mind needs a Mac with Apple silicon and macOS 26.

## Why Mind exists

[mymind](https://mymind.com) showed how good a private, beautiful place for everything you want to remember can be. It is also a paid subscription, and not everyone can afford one.

**Mind doesn't try to replace mymind.** It offers another way in, for people who can't pay, or who want everything to stay on their own computer: free, offline, with code anyone can read.

mymind has real advantages, and for many people it is the better choice:

| | mymind | Mind |
|---|---|---|
| **Where it runs** | Web, iPhone, Android, Mac, browser extensions | One Mac app, with an extension for Chrome, Edge, Arc and Brave |
| **On your phone** | Yes, with apps that stay in sync | No |
| **Setting up** | Sign up, and everything is there on every device | Download, allow the app in System Settings, needs a recent Mac |
| **Who looks after it** | A small dedicated team, funded by its members | A personal project, improved when time allows |
| **Where your things live** | On their servers, private and without ads | On your Mac, and in your own iCloud Drive if you use it |
| **Without a connection** | Built around an online service | Everything you kept is there |
| **Price** | [Subscription](https://mymind.com/pricing) | Free, GPL-3.0 |

If you can afford mymind and want your memory on your phone too, go and support the people who make it. If you already use it, Mind can import its CSV export.

<sub>Mind is an independent project. It is not affiliated with, endorsed by or connected to mymind, inc. “mymind” is their name, used here only to refer to their product. Comparison written in December 2026: check their site for what is current.</sub>

## What it does

- **Keep anything, from anywhere.** Drop it, paste it, use the Share menu, the browser extension, or a shortcut in any app: `⌃⌥M` opens a small bar, `⌃⌥G` keeps what is selected, `⌃⌥S` keeps a piece of the screen.
- **Never file.** Titles, tags and summaries are found on the Mac. Images are recognised (subject, material, style, famous places and works), and the text inside them can be searched.
- **Product cards.** Something you saw in a shop arrives cut out from its background, with its price on a tag, its brand and its material.
- **Search as you think.** Words, colours (`bleu`), types (`livres`), tags (`#voyage`), moments (`hier`, `two weeks ago`, `été 2024`). Typos are forgiven, and `-` excludes.
- **Read.** Saved articles without the clutter, EPUB and PDF books, highlights, reading aloud.
- **Write.** Notes that format themselves, with links between cards. Any note can grow into a book, a thesis or a report, with chapters, sources in ten citation styles, real typeset pages and a cover.
- **Same vibe.** From one image, a wall of everything that feels like it.
- **Serendipity.** A quiet walk through what you had forgotten.
- **Leave whenever you like.** PDF, Word, EPUB, Markdown, LaTeX, CSV, JSON, BibTeX. Your original files are never locked in.

## A look around

<table>
  <tr>
    <td width="50%" valign="top"><img src="docs/screenshots/album.webp" alt="An album card: the record slides out of its sleeve, with the track list on the right"><br><b>An album</b> slides out of its sleeve, with its tracks beside it.</td>
    <td width="50%" valign="top"><img src="docs/screenshots/reader.webp" alt="An article open for reading, with a short summary, tags and colours on the right"><br><b>An article</b>, clean and kept for good, with a short summary, tags and colours.</td>
  </tr>
  <tr>
    <td valign="top"><img src="docs/screenshots/same-vibe.webp" alt="The Same vibe wall: a beach at sunrise surrounded by images with similar tones"><br><b>Same vibe</b>: by mood, colours or subject, worked out on the Mac.</td>
    <td valign="top"><img src="docs/screenshots/serendipity.webp" alt="Serendipity: a photo of a desert road in the centre, two blurred cards on either side, with buttons to let go or keep"><br><b>Serendipity</b>: old cards come back one at a time. Keep them or let them go.</td>
  </tr>
  <tr>
    <td valign="top"><img src="docs/screenshots/write.webp" alt="The writing desk: chapters on the left, the page being written in the centre"><br><b>Writing a book</b>: the outline on the left, the page in the centre, notes in the text.</td>
    <td valign="top"><img src="docs/screenshots/book.webp" alt="The same book as typeset pages, two facing pages with drop capitals and page numbers"><br><b>The same book</b>, typeset, ready for PDF, print, Word or EPUB.</td>
  </tr>
  <tr>
    <td valign="top"><img src="docs/screenshots/export.webp" alt="The export panel: a preview of a recipe and a choice of formats"><br><b>Export</b> shows the result before writing it.</td>
    <td valign="top"><img src="docs/screenshots/library-dark.webp" alt="The library in dark mode"><br><b>Dark mode</b>, with the light of your own cards.</td>
  </tr>
</table>

## Install

1. Download **`Mind-2.1.dmg`** from the [latest release](https://github.com/LivingTwice/Mind/releases/latest), open it, and drag Mind into Applications.
2. Open Mind. macOS blocks it the first time, because the app isn't notarised: that requires a paid Apple developer account.
3. Go to **System Settings › Privacy & Security**, scroll down, and click **Open Anyway**.

Prefer not to trust a download? [Build it yourself](#build-from-source): one command, no dependencies.

Good to know:

- The first time it opens, a two-minute tour (in French) shows the essentials. It stays in **Aide › Visite guidée** afterwards.
- Tags and summaries are at their best with Apple Intelligence turned on. Without it, simpler rules take over.
- Once in Applications, Mind starts with your Mac and waits in the menu bar. `⌥⌘Q` quits it completely, and Réglages › Partout turns this off.
- After an update, macOS may ask again for the permissions you had given.

## Your data stays with you

No account, no server, no analytics, no ads. Everything is in `~/Library/Application Support/Mind`, and works without a connection. The code is public so that anyone can check. Here is what can leave your Mac:

| What | When | How to stop it |
|---|---|---|
| **The pages you keep** | Mind opens their address to save them | Only happens when you keep a link |
| **A title, an author, an ISBN, an address** | On by default: to complete a card from public catalogues (Wikipedia, Open Library, Apple, MusicBrainz, YouTube Music for track lists, Apple Maps for places…) | Réglages › Esprit › « Compléter en ligne » |
| **A few search words** | Only when you look for a cover, a quote or something similar | The same setting |
| **Album playback** | Only when you press play, through YouTube's player | Don't press play |
| **Your library** | On by default if iCloud Drive is active: to sync between your own Macs, through your own iCloud | Réglages › iCloud |
| **Excerpts, to DeepSeek** | Off by default: an optional online AI, with your own key | Leave it off. [What it sends](docs/guide.md#tes-données) |

Your images are never uploaded to be recognised: that happens on the Mac, unless you turn on DeepSeek *and* its separate option for images.

## Build from source

You need Xcode 26 on a Mac with Apple silicon. There are no dependencies.

```bash
git clone https://github.com/LivingTwice/Mind.git
cd Mind
./build.sh
```

The first build downloads the image recognition model (184 MB) from Hugging Face and checks its fingerprint. `Mind.app` then appears in the folder. `./build.sh installer` also puts it in `~/Applications`.

To open the project in Xcode instead, run `./Outils/regard/telecharger.sh` once beforehand.

```bash
./Essais/lancer.sh unites   # the rules alone, quick
./Essais/lancer.sh          # everything, on disposable libraries: yours is never opened
```

## How it is made

About 27,000 lines of Swift and SwiftUI, SQLite, and Apple's own frameworks. Names, comments and tests are in French.

| Folder | What is in it |
|---|---|
| `Mind/Model`, `Mind/Data` | Cards, search, SQLite database, iCloud sync |
| `Mind/Intake` | Capture: links, files, catalogues |
| `Mind/Brain` | On-device intelligence: titles, summaries, tags, similarity |
| `Mind/Artwork` | Drawn covers, records, books and papers |
| `Mind/Editor`, `Mind/Interface` | Notes, reading, screens |
| `Mind/Press`, `Mind/Export` | Books and theses, typesetting, export formats |
| `Mind/Outside`, `Partage` | Menu bar, shortcuts, Share menu |
| `Mind/Resources/Extension` | Browser extension |
| `Essais` | Tests: rules, scripted scenarios, extension |

Ideas, bug reports and translations are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md). For a security problem, see [SECURITY.md](SECURITY.md).

## Licence

Mind is free software, under the **GNU General Public License**, version 3 or (at your option) any later version. See [`LICENSE`](LICENSE).

The image recognition model is SigLIP 2, by Google (Apache 2.0). The sample photos come from Unsplash. Details are in [`THIRD_PARTY.md`](THIRD_PARTY.md).
