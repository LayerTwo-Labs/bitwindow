use qrcodegen::{QrCode, QrCodeEcc, QrSegment, Version};

use crate::Error;

/// A QR code with no quiet zone. `modules` holds `size * size` entries, row by row, 1 for a dark module.
#[derive(Debug, PartialEq, Eq, serde::Serialize)]
pub struct QrMatrix {
    pub size: u32,
    #[serde(with = "serde_bytes")]
    pub modules: Vec<u8>,
}

/// `text` as a QR code at error correction level L in one numeric, alphanumeric or byte segment, at the
/// smallest version that holds it, with the mask of the lowest penalty.
pub fn encode(text: &str) -> Result<QrMatrix, Error> {
    let code = QrCode::encode_segments_advanced(
        &QrSegment::make_segments(text),
        QrCodeEcc::Low,
        Version::MIN,
        Version::MAX,
        None,
        false,
    )
    .map_err(Error::QrEncode)?;
    let size = code.size();
    let modules = (0..size)
        .flat_map(|y| (0..size).map(move |x| (x, y)))
        .map(|(x, y)| u8::from(code.get_module(x, y)))
        .collect();
    Ok(QrMatrix {
        size: size as u32,
        modules,
    })
}

/// The text of the first QR code in an RGBA frame, or None if no code in it decodes.
pub fn decode(rgba: &[u8], width: u32, height: u32) -> Result<Option<String>, Error> {
    let (w, h) = (width as usize, height as usize);
    if w.checked_mul(h).and_then(|n| n.checked_mul(4)) != Some(rgba.len()) {
        return Err(Error::QrFrameSize {
            width,
            height,
            len: rgba.len(),
        });
    }
    let mut image = rqrr::PreparedImage::prepare_from_greyscale(w, h, |x, y| {
        let i = (y * w + x) * 4;
        let (r, g, b) = (
            u32::from(rgba[i]),
            u32::from(rgba[i + 1]),
            u32::from(rgba[i + 2]),
        );
        ((77 * r + 150 * g + 29 * b + 128) >> 8) as u8
    });
    for grid in image.detect_grids() {
        let mut content = Vec::new();
        // A blurred or cut-off code fails here; the camera loop reads the next frame.
        if grid.decode_to(&mut content).is_ok() {
            return Ok(Some(String::from_utf8_lossy(&content).into_owned()));
        }
    }
    Ok(None)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn frame(code: &QrMatrix, scale: usize, border: usize) -> (Vec<u8>, u32) {
        let size = code.size as usize;
        let side = (size + 2 * border) * scale;
        let mut rgba = vec![255; side * side * 4];
        for y in 0..size {
            for x in 0..size {
                if code.modules[y * size + x] == 0 {
                    continue;
                }
                for dy in 0..scale {
                    for dx in 0..scale {
                        let i =
                            (((y + border) * scale + dy) * side + (x + border) * scale + dx) * 4;
                        rgba[i..i + 3].fill(0);
                    }
                }
            }
        }
        (rgba, side as u32)
    }

    fn rows(code: &QrMatrix) -> Vec<String> {
        code.modules
            .chunks(code.size as usize)
            .map(|row| {
                row.iter()
                    .map(|&m| if m == 1 { '#' } else { '.' })
                    .collect()
            })
            .collect()
    }

    /// The matrix uqr 0.1.3 gives for `encode("HELLO WORLD", { border: 0 })`.
    #[test]
    fn encode_matches_uqr() {
        let code = encode("HELLO WORLD").unwrap();
        assert_eq!(
            rows(&code),
            [
                "#######...#.#.#######",
                "#.....#.#.#.#.#.....#",
                "#.###.#.#.##..#.###.#",
                "#.###.#.....#.#.###.#",
                "#.###.#.#####.#.###.#",
                "#.....#.###...#.....#",
                "#######.#.#.#.#######",
                "........#............",
                "##.#..##..###.###.##.",
                "###.##..#.##....#...#",
                "#.#...#..#.#.##..#.#.",
                "#.####.###..####..###",
                "...#####.###..###.#.#",
                "........#....##.#.###",
                "#######.#..##.##..#.#",
                "#.....#...#...##.#...",
                "#.###.#..##.####.##.#",
                "#.###.#.#.#..###.#.##",
                "#.###.#...##.###.#..#",
                "#.....#.#.###...##..#",
                "#######.#.#..#.#.#...",
            ]
        );
    }

    #[test]
    fn encode_picks_the_smallest_version() {
        assert_eq!(encode("").unwrap().size, 21);
        assert_eq!(encode(&"1".repeat(41)).unwrap().size, 21);
        assert_eq!(encode(&"1".repeat(42)).unwrap().size, 25);
        assert_eq!(encode(&"a".repeat(2953)).unwrap().size, 177);
        assert!(matches!(encode(&"a".repeat(2954)), Err(Error::QrEncode(_))));
    }

    #[test]
    fn decode_reads_encode() {
        for text in [
            "bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq",
            "bitcoin:tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx?amount=0.001&label=Caf%C3%A9",
            "UR:CRYPTO-PSBT/1-3/LPADAXCFAXHLCYYNRYWYTSHDGYOEADCSFNYKAEYKAEWKAEWKAOCYMKNSFNYA",
            "Grüße 💸",
        ] {
            let code = encode(text).unwrap();
            let (rgba, side) = frame(&code, 4, 4);
            assert_eq!(
                decode(&rgba, side, side).unwrap().as_deref(),
                Some(text),
                "{text}"
            );
        }
    }

    #[test]
    fn decode_finds_no_code_in_a_blank_frame() {
        let rgba = vec![255; 64 * 48 * 4];
        assert_eq!(decode(&rgba, 64, 48).unwrap(), None);
    }

    #[test]
    fn decode_refuses_a_wrong_frame_size() {
        assert!(matches!(
            decode(&[0; 15], 2, 2),
            Err(Error::QrFrameSize { len: 15, .. })
        ));
    }
}
