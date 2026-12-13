// The idle loop visits the same poses as the opening of every gift film.
// All three lids are still closed throughout this range.
export function giftEntryTime(loopFraction) {
  return .08 + .1125 * (1 - Math.cos(2 * Math.PI * loopFraction));
}
