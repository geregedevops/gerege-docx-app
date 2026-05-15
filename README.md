# Gerege DocX

> Markdown → Гэрэгэ template DOCX-ийн macOS native GUI generator.
> `gerege-doc-toolkit`-ийг repo дотор нь vendor хийж, pandoc + Lua +
> post-process pipeline-ийг SwiftUI-оор удирддаг.

## Юу хийдэг вэ

- `.md` файл эсвэл фолдер сонгоод, нэг товч дарж бүгдийг docx-руу хөрвүүлнэ.
- Гэрэгэ Blue Template v1.1-ийн cover, header (project name), footer
  (document name + classification + page) автомат бөглөнө.
- Mermaid + PlantUML диаграммыг VSCode-маяг тохиргоотойгоор PNG-руу render
  хийж docx-д embed хийнэ.
- Build progress-ийг streaming log-аар харуулна.

## Compile / run — 3 арга

### A) Xcode project (хамгийн нийтлэг)

```bash
cd gerege-docx-app
xcodegen generate          # GeregeDocX.xcodeproj үүсгэнэ (`project.yml`-аас)
open GeregeDocX.xcodeproj  # Xcode дотор нээж Cmd+R дарна
```

эсвэл CLI-аас:

```bash
xcodebuild -project GeregeDocX.xcodeproj -scheme GeregeDocX -configuration Release build
# → ~/Library/Developer/Xcode/DerivedData/GeregeDocX-*/Build/Products/Release/GeregeDocX.app
```

xcodegen суулгаагүй бол: `brew install xcodegen`.

### B) Bundled .app (double-clickable)

```bash
./scripts/make-app.sh            # build/GeregeDocX.app
./scripts/make-app.sh ~/Desktop  # эсвэл install location өгч болно
```

Энэ нь release binary build хийгээд Info.plist + ad-hoc codesign-той `.app`
bundle үүсгэнэ. Мөн дотоод `gerege-doc-toolkit/`-ийг app bundle-ийн
`Contents/Resources/` руу copy хийнэ. Дараа нь `open ./build/GeregeDocX.app`.

### C) Swift Package Manager (хурдан dev)

```bash
swift build               # Debug build
swift run GeregeDocX      # ажиллуулах
swift build -c release    # Release binary (.build/release/GeregeDocX)
```

Шаардлага: macOS 14+ + Swift 5.9+ (Xcode 15+).

## Шаардлагатай гадны tool

App автоматаар Homebrew + system path-ыг шалгана. Build-ийн өмнө доорхиудыг
суулгаж байх:

| Tool | Зорилго | Install |
|---|---|---|
| `pandoc` | Markdown → docx | `brew install pandoc` |
| `python3` | Post-process helper-ууд | macOS default |
| `mmdc` эсвэл `npx` | Mermaid render | `npm i -g @mermaid-js/mermaid-cli` |
| `plantuml` | PlantUML render (optional) | `brew install plantuml` |
| `soffice` | PDF (optional, `--pdf` toggle) | `brew install --cask libreoffice` |

App-ийн дээд хэсэгт ногоон/улаан icon-аар status харуулна.

## UI хэрэглээ

1. **Input** — markdown файл эсвэл олон файлтай фолдер. Folder бол recursive.
2. **Output** — docx гарах фолдер. Source бүтэцтэй ижил байдлаар үүсгэгдэнэ.
3. **Project** — header дээр гарах project name (жишээ `e-ID Mongolia v2`).
   `--project` flag-аар toolkit-руу шилждэг.
4. **Toolkit** — default-оор repo доторх эсвэл bundled
   `gerege-doc-toolkit/`-ийг auto-detect хийнэ. Хэрэв өөр toolkit хэрэглэх бол
   замыг override хийж болно.
5. **Render diagrams** — mermaid/plantuml блок-ыг PNG-руу хөрвүүлэх toggle
   (`--no-diagrams` flag-аар toolkit pipeline-д дамжина).
6. **Also generate PDF** — LibreOffice headless-ээр docx → pdf нэмэлт алхам.
7. **Build** товч → progress + per-file log.
8. **Show in Finder** — output фолдерыг нээж харуулна.

## Архитектур

```
gerege-docx-app/
├── Sources/GeregeDocX/   ← SwiftUI app
├── gerege-doc-toolkit/   ← vendored build pipeline, template, blueprint
└── scripts/make-app.sh   ← bundled .app assembler
```

Build pipeline-ыг app дотор rewrite хийгээгүй. App нь vendored
`gerege-doc-toolkit/scripts/build.sh`-г Process-ээр дуудаж stdout-ыг log-руу
stream хийдэг.

## Persistence

UserDefaults-д хадгална:
- `inputPath`, `outputPath`, `projectName`, `toolkitPath`
- `generatePDF`, `renderDiagrams`

Дараагийн launch-д шууд бөглөгдсөн ирнэ.

## Distribution (cause for the future)

Энэхүү SPM project нь `swift run`-ээр шууд ажиллана. Бодит `.app` bundle
үүсгэх бол:

1. Xcode project руу хөрвүүлж (`File → New → Project → macOS App`)
2. Сурс файлуудыг hooks
3. Notarization + sandbox enable (Process spawn бол sandbox-аас гаргах
   entitlement нэмэх)
4. `xcrun notarytool` ашиглан notarize

App-ийн Process spawn нь sandbox-той зөрчилдвөл `com.apple.security.app-sandbox`-ыг
false болгох эсвэл `com.apple.security.temporary-exception.files.absolute-path.read-write`
гэх мэт exception нэмэх хэрэгтэй.

## Lifecycle

App-ийг build хийхэд `swift build` нь `.build/debug/GeregeDocX` binary үүсгэнэ.
Release build:

```bash
swift build -c release
```

`.build/release/GeregeDocX`-ыг шууд ажиллуулж болно.

## Лиценз

Toolkit-ийн нэгэн адил MIT.
