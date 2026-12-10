///|
/// One resolved CSS `text-shadow` layer: offsets and blur in points (`em`
/// already multiplied by the node's font size), colour resolved against the
/// node's design system.
#derive(Eq, @debug.Debug)
pub(all) struct TextShadow {
  dx : Double
  dy : Double
  blur : Double
  color : @TailwindTokens.RgbaColor
}

///|
fn split_top_level(raw : String, sep : Char) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  let mut depth = 0
  for c in raw {
    if c == '(' {
      depth += 1
    } else if c == ')' {
      depth -= 1
    }
    let is_sep = depth == 0 &&
      (c == sep || (sep == ' ' && (c == '\t' || c == '\n')))
    if is_sep {
      let s = buf.to_string()
      if !s.is_empty() {
        out.push(s)
      }
      buf.reset()
    } else {
      buf.write_char(c)
    }
  }
  let s = buf.to_string()
  if !s.is_empty() {
    out.push(s)
  }
  out
}

///|
fn text_shadow_length(tok : String, font_size : Double) -> Double? {
  let (num, mul) = match tok.strip_suffix("rem") {
    Some(n) => (n.to_owned(), 16.0)
    None =>
      match tok.strip_suffix("em") {
        Some(n) => (n.to_owned(), font_size)
        None =>
          match tok.strip_suffix("px") {
            Some(n) => (n.to_owned(), 1.0)
            None => (tok, 1.0)
          }
      }
  }
  if num.is_empty() {
    return None
  }
  let v : Double? = Some(@string.parse_double(num)) catch { _ => None }
  v.map(fn(x) { x * mul })
}

///|
/// Parse a CSS `text-shadow` value (`<dx> <dy> [<blur>] [<color>]`, comma
/// separated; `px` / `em` / `rem` lengths; `var(--color-*)` or literal colours).
/// Layers that do not parse are dropped.
pub fn parse_text_shadows(
  raw : String,
  design : @TailwindTokens.DesignSystemSpec,
  dark~ : Bool = false,
  font_size~ : Double = 14.0,
  current_color~ : @TailwindTokens.RgbaColor = @TailwindTokens.RgbaColor::black(),
) -> Array[TextShadow] {
  let trimmed = raw.trim().to_owned()
  if trimmed.is_empty() || trimmed == "none" {
    return empty_text_shadows
  }
  let out : Array[TextShadow] = []
  for layer in split_top_level(trimmed, ',') {
    let lens : Array[Double] = []
    let mut color = current_color
    let mut ok = true
    for tok in split_top_level(layer, ' ') {
      match text_shadow_length(tok, font_size) {
        Some(v) => lens.push(v)
        None => {
          let name = match tok.strip_prefix("var(") {
            Some(rest) =>
              match rest.strip_suffix(")") {
                Some(inner) => Some(inner.trim().to_owned())
                None => None
              }
            None => None
          }
          let resolved = match name {
            Some(n) => design.resolve_color(n, dark~)
            None =>
              if tok == "currentColor" || tok == "currentcolor" {
                Some(current_color.to_u32())
              } else {
                @TailwindTokens.parse_css_color(tok)
              }
          }
          match resolved {
            Some(u) => color = @TailwindTokens.RgbaColor::from_u32(u)
            None => ok = false
          }
        }
      }
    }
    if ok && lens.length() >= 2 && color.a() > 0 {
      out.push({
        dx: lens[0],
        dy: lens[1],
        blur: if lens.length() >= 3 {
          lens[2].max(0.0)
        } else {
          0.0
        },
        color,
      })
    }
  }
  if out.is_empty() {
    empty_text_shadows
  } else {
    out
  }
}
