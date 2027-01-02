// How a photo on a form is framed: turned by quarters, then cut to a part of itself. Its file never changes. The text it
// is kept as is Photo::Framing's: the turn, then the part's left, top, width and height in ten-thousandths.
export const WHOLE = 10000
const LONGEST_DRAWN = 1200

export const framingOf = (photo) => photo.querySelector("[data-photo-framing]")
export const pictureOf = (photo) => photo.querySelector("[data-photo-side] img")

// As it is framed on this form, or else as the server drew it.
export const framingNow = (photo) => framingOf(photo).value || framingOf(photo).dataset.drawn || ""

const fileOf = (photo) => photo.querySelector("input[type=file]")?.files[0]
export const numbersOf = (framing) => (framing ? framing.split(" ").map(Number) : [0, 0, 0, WHOLE, WHOLE])

// Not one the browser can't draw, nor one of someone else's.
export function framable(photo) {
  const undrawn = photo.querySelector("[data-photo-undrawn]")
  return Boolean(framingOf(photo) && pictureOf(photo) && (!undrawn || undrawn.hidden) && (framingOf(photo).dataset.whole || fileOf(photo)))
}

// A quarter to the right, what was cut from it turning too.
export function turned(framing) {
  const [turn, left, top, width, height] = numbersOf(framing)
  return [(turn + 90) % 360, WHOLE - top - height, left, height, width].join(" ")
}

// The file just chosen, or the saved photo with nothing cut from it.
export async function wholeOf(photo) {
  const file = fileOf(photo)
  const image = new Image()
  image.src = file ? URL.createObjectURL(file) : framingOf(photo).dataset.whole
  try {
    await image.decode()
  } finally {
    if (file) URL.revokeObjectURL(image.src)
  }
  return image
}

export function pictureDrawn(image, framing) {
  const canvas = drawn(image, numbersOf(framing))
  return new Promise((resolve) => canvas.toBlob(resolve, "image/webp", 0.9))
}

function drawn(image, [turn, left, top, width, height]) {
  const sides = [image.naturalWidth, image.naturalHeight]
  const [across, down] = turn % 180 === 0 ? sides : sides.toReversed()
  const cut = [width * across, height * down].map((side) => side / WHOLE)
  const scale = Math.min(1, LONGEST_DRAWN / Math.max(...cut))
  const canvas = Object.assign(document.createElement("canvas"), { width: Math.round(cut[0] * scale), height: Math.round(cut[1] * scale) })
  const pen = canvas.getContext("2d")
  pen.scale(scale, scale)
  pen.translate(across / 2 - (left * across) / WHOLE, down / 2 - (top * down) / WHOLE)
  pen.rotate((turn * Math.PI) / 180)
  pen.drawImage(image, -sides[0] / 2, -sides[1] / 2)
  return canvas
}
