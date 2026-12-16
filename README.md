# koreader-textcolors

Pick your own text and page colors for reflowable books (EPUB, FB2, MOBI, AZW3, HTML, TXT, DOCX…).
PDFs, DjVu, comics (CBZ) and the KOReader menus are left untouched.
Built for color e-ink readers such as the Kobo Libra Colour; works on any KOReader device.

<p>
<img src="screenshots/picker.png" width="24%"> <img src="screenshots/sage-theme.png" width="24%"> <img src="screenshots/night-colors.png" width="24%"> <img src="screenshots/menu.png" width="24%">
</p>
<p>
<img src="screenshots/picker-vivid.png" width="24%"> <img src="screenshots/ocean-vivid.png" width="24%">
</p>

## Install on a Kobo (e.g. Libra Colour)
1. Connect the Kobo to your computer with USB.
2. Download this repo (Code → Download ZIP) and copy the `textcolors.koplugin` folder into `.adds/koreader/plugins/` on the Kobo.
   (`.adds` is a hidden folder; turn on "show hidden files" if you don't see it.)
3. Eject, open KOReader, then restart KOReader (top menu → ☰ → Exit → Restart KOReader).
4. Make sure **Settings (gear) → Screen → Color rendering** is on, or colors show as gray.

## Use
Open a book, tap the top of the screen, go to the **document tab** (second icon) →
**Text & background colors**:

- **Use custom colors**: on/off for all books.
- **Use them in this book**: turn them off for a single book.
- **Choose colors…** opens the picker:
  - A live preview with a contrast rating at the top.
  - Tap **Text** or **Background** to choose which one you are editing, then tap a swatch.
  - Switch between **Calm colors** (soft, muted tones) and **Vivid colors** (stronger tones
    that still show clearly on color e-ink). The picker remembers which set you used last.
  - Fine-tune with **Hue / Saturation / Brightness** buttons.
  - **Hex…** types an exact color, **Swap** exchanges text and background,
    **Themes…** has ready-made calm and vivid themes, and lets you save your own (long-press ★ themes to delete).
  - **Apply** saves and repaints the book.
- **Night mode**: by default night mode just inverts the page like normal.
  Turn on **Use custom colors in night mode** and pick separate night colors;
  they show on screen exactly as picked.
- **Recolor all text**: also recolors headings, links and text the book colors itself.
- **Color the status bar too**: paints the bottom status bar with the page background.

Gestures: **Settings → Taps and gestures → Gesture manager** offers two actions:
"Toggle custom text & background colors" and "Choose text & background colors".

## Tips for color e-ink
Color e-ink makes every color look duller than on a phone, so if the calm set looks too
subtle on your device, try the vivid set or press Saturation +10 a few times.
Light, muted backgrounds with dark text read best for long sessions. The contrast line in the
picker helps; aim for "good" (4.5:1) or better.
Changing the text color re-lays out the book, which can take a moment on long books.

## Compatibility
Tested with KOReader 2026.07.1.

## License
MIT, see [LICENSE](LICENSE).
