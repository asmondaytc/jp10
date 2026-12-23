# The font

`9x18.bdf` and `9x18B.bdf` are X's own fixed font, regular and bold, from
font-misc-misc 1.1.3 (https://www.x.org/releases/individual/font/). Its
licence, in the file COPYING there and in each font's COPYRIGHT line:

> "Public domain font.  Share and enjoy."

Only the characters `jpterm` uses are here, each one as it was: Latin, Greek,
Cyrillic, punctuation, the euro sign, arrows, mathematics, box drawing, blocks,
shapes and braille. `bdffont` turns the two files into `../jpglyphs.j10`:

    jp10 build bdffont.j10
    ./bdffont 9x18.bdf 9x18B.bdf > ../jpglyphs.j10
