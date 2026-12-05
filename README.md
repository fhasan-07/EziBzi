# EziBzi 1.0.0

A small offline app that makes personalised DOCX and PDF documents from
templates with `{{Placeholders}}`. For Windows.

**Status:** first version of the code. It has not yet been compiled or run.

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
- No tables, images, logos or signature images.
- Paragraph spacing is fixed; line spacing can be changed.
- DOCX files do not contain fonts; another computer may substitute them.
- PDF needs Microsoft Edge. SolaimanLipi, Kalpurush and Nikosh must be installed.
- Excel: only the first sheet; formula cells count as empty; number formats such
  as leading zeros may be lost (store such cells as text).
- Every placeholder needs a value.
- The preview is approximate.
- Android and Linux are not supported yet.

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
| excel_plus | Excel import | MIT |

Their own dependencies have their own licences; review them before publishing.

## Contributing
Open an issue first. Keep changes small, add tests for `lib/core/`, run
`dart format .` and `flutter test`. Do not commit real personal data.

## Licence
MIT. See `LICENSE`.
