# EziBzi 1.6.1

Created by **S M Fuad Hasan**.

A small offline app that makes personalised DOCX and PDF documents from
templates with `{{Placeholders}}`. For Windows and Debian-based Linux
(Ubuntu, Linux Mint and similar).

Get it from the [Microsoft Store](https://apps.microsoft.com/detail/9N9W47NHLMLF)
or from the [Releases](https://github.com/fhasan-07/EziBzi/releases) page.

## New in 1.6.1
Fix: **Check for updates** now reads the release page instead of the GitHub API
(which can be refused when many people share one internet address), and shows the
reason if the check still fails.

## Install on Linux with apt
Add the EziBzi repository once, then install and update like any other package
(Ubuntu 22.04+, Debian 12+, Linux Mint 21+, 64-bit):

    curl -fsSL https://github.com/fhasan-07/EziBzi/releases/latest/download/ezibzi-archive-keyring.gpg | sudo tee /usr/share/keyrings/ezibzi-archive-keyring.gpg > /dev/null
    echo "deb [arch=amd64 signed-by=/usr/share/keyrings/ezibzi-archive-keyring.gpg] https://github.com/fhasan-07/EziBzi/releases/latest/download ./" | sudo tee /etc/apt/sources.list.d/ezibzi.list
    sudo apt update
    sudo apt install ezibzi

Later, `sudo apt update && sudo apt upgrade` installs new versions.

## New in 1.6.0
Linux support. GitHub builds a `.deb` package and a `.tar.gz` for 64-bit Linux
(Ubuntu 22.04+, Debian 12+, Linux Mint 21+).

Install: `sudo apt install ./ezibzi_1.6.0_amd64.deb`, then open **EziBzi** from
the menu or run `ezibzi`.

- DOCX works without anything extra. PDF needs Chromium or Google Chrome
  (Microsoft Edge or Brave also work): `sudo apt install chromium` (on Ubuntu,
  Chromium may be a snap; that works too).
- Recommended fonts: `sudo apt install fonts-noto-core fonts-crosextra-carlito fonts-liberation`.
  Bangla needs a Unicode Bangla font such as Noto Sans Bengali.
- Paste image and Share (copy file) need `xclip` (X11) or `wl-clipboard` (Wayland).
- Data is kept in `~/.local/share/EziBzi`.
- **Show in folder** opens the folder (Linux file managers cannot select a file).

## New in 1.5.1
The EziBzi logo is shown in the app (side bar and About window). The website
in `docs/` is fixed (logo paths, `robots.txt`, `sitemap.xml`).

## New in 1.5.0
Check for updates in the About window. Paste image button in the editor (a
picture copied from Word, a web page or the Snipping Tool). Share buttons on
the Output page (copy the files to the clipboard, copy and open the email
program, show in folder). No new packages: Windows PowerShell and Explorer are
used.

## New in 1.4.0
Click a picture in the text to get corner handles and options: Square (text
flows around it), In front of text, Behind text, Fit text width, Delete.
Free pictures are placed in the pad designer, which now shows the real text
underneath. Items can show on every page or on the first page only. Header and
footer images sit flush with the top and bottom edge of the page and the text
margins follow them.

## New in 1.3.0
Pad design works like a word processor: select an item to get corner handles
(resize, proportional), a round handle (turn), drag, arrow keys, Delete key,
list of all items with delete and lock buttons, undo/redo, snapping to the page
middle and margins, zoom. Watermarks (text or image) can be resized freely.
Header and footer images set the margins automatically, margins can be dragged
on the page, and a warning with a "Fit margins" button appears when the pad
overlaps the text. Images can have their white background removed. The editor
has zoom. Items may bleed past the page edge.

## New in 1.2.0
Pad design (header, footer, logo, signature, watermark), portrait/landscape,
paper-shaped editor with approximate page guides, exact PDF preview with page
count, template backup and sharing (`.ezibzi`).

## New in 1.1.0
Images, page size and margins, watermark, Word (.docx) import, plain-text paste,
several manual entries, spreadsheet help and sample, combined output, own icon.

## Own app icon
Add `assets/app_icon.ico` (256x256 recommended) and build again.

## Use
1. **Templates** > Add Template. Type the text and use `{{Name}}` for variables.
2. **Generate** > pick the template, then enter values or choose `.xlsx`/`.csv`.
3. Choose DOCX and/or PDF and an output folder. Results appear in **Output**.

Try it with `samples/people.csv`.

## Build without installing anything (GitHub)
Upload all files, including the `.github` folder, to a GitHub repository.
Open **Actions**, wait for the build, and download `EziBzi-windows`. Unzip it
and run `ezibzi.exe`. Keep all the files in that folder together.

## Build on your PC
Install the latest stable Flutter (Dart 3.11 or newer) and Visual Studio with "Desktop development with C++".

    flutter create --platforms=windows --project-name ezibzi .
    del test\widget_test.dart
    flutter pub get
    flutter test
    flutter run -d windows
    flutter build windows --release

Internet is needed to build. The app itself works offline.

## Project layout
- `lib/core/` document engine, spreadsheets, storage, export (no screens)
- `lib/ui/` the screens
- `test/` tests for `lib/core/`

Templates and settings are stored in `%APPDATA%\EziBzi\ezibzi.db`.
Spreadsheet data and entered values are not saved by the app.

## Limits
- Bangla must be Unicode. Old ANSI Bangla fonts (Bijoy style) are not supported.
- No tables. Imported tables become tab-separated lines.
- Body images are in line with text until you click them and choose Square
  (text flows around), In front of or Behind text. Pad items can be anywhere
  and repeat on every page, or show on the first page only. Square wrapping
  hugs the left or right edge of the text and the editor does not show it
  (Exact preview does).
- The PDF is the reference; Microsoft Word may differ slightly.
- Exact preview leaves a temporary PDF until the next preview.
- Word import does not keep footers, text boxes, floating positions or page
  breaks; a header is placed at the top of page 1.
- Paragraph spacing is one value for the whole template.
- The editor is not a page view: sizes and line breaks differ from the output.
- DOCX files do not contain fonts; another computer may substitute them.
- PDF needs Microsoft Edge (Windows) or Chromium/Chrome (Linux). On Windows SolaimanLipi, Kalpurush and Nikosh must be installed.
- Excel: only the first sheet; formula cells count as empty; number formats such
  as leading zeros may be lost (store such cells as text).
- Every placeholder needs a value.
- The preview is approximate.
- Android is not supported. Linux builds are for Debian-based 64-bit systems.

## Release checklist
- [ ] Bangla typing, cursor movement and deleting in the editor
- [ ] DOCX opens in Microsoft Word without repair; Bangla bold looks right
- [ ] PDF is correct with the internet off, and with Edge already open
- [ ] Bangla filenames and a Windows user name containing spaces
- [ ] Excel dates, empty cells, 200+ records, a damaged file
- [ ] Long documents, repeated placeholders, light and dark themes

## Dependencies
| Package | Used for | Licence |
|---|---|---|
| flutter_quill | editor | MIT |
| file_selector | file and folder dialogs | check its pub.dev page |
| sqlite3 | local storage | MIT |
| archive | writing DOCX | MIT |
| csv | CSV import | MIT |
| xml | reading Word files | MIT |
| excel_plus | Excel import | MIT |

Their own dependencies have their own licences; review them before publishing.

## Contributing
Open an issue first. Keep changes small, add tests for `lib/core/`, run
`dart format .` and `flutter test`. Do not commit real personal data.

## Licence
MIT. See `LICENSE`.
