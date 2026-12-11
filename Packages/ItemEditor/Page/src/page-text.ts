/** A change from one text to another: `removed` code units at `start` give way to `inserted`. Offsets count UTF-16 code
 *  units, as JavaScript's strings do, so the app measures them the same way. */
export interface Splice {
  start: number
  removed: number
  inserted: string
}

const isLeadSurrogate = (unit: number) => unit >= 0xd800 && unit <= 0xdbff
const isTrailSurrogate = (unit: number) => unit >= 0xdc00 && unit <= 0xdfff

/** Compared natively a chunk at a time, so a long text costs little more than a short one. */
const chunk = 4096

/** How many code units `before` and `after` share at their starts, up to `limit`. */
function sharedStart(before: string, after: string, limit: number): number {
  let at = 0
  while (at + chunk <= limit && before.startsWith(after.slice(at, at + chunk), at)) at += chunk
  while (at < limit && before.charCodeAt(at) === after.charCodeAt(at)) at++
  return at
}

/** How many code units `before` and `after` share at their ends, up to `limit`. */
function sharedEnd(before: string, after: string, limit: number): number {
  let count = 0
  while (
    count + chunk <= limit &&
    before.endsWith(
      after.slice(after.length - count - chunk, after.length - count),
      before.length - count,
    )
  )
    count += chunk
  while (
    count < limit &&
    before.charCodeAt(before.length - count - 1) === after.charCodeAt(after.length - count - 1)
  )
    count++
  return count
}

/** The one change that turns `before` into `after`, found from the text they share at each end. Neither end of the
 *  change falls inside a surrogate pair, so the inserted text is whole characters and each offset is one the app can
 *  find in its own text. */
export function splice(before: string, after: string): Splice {
  const shorter = Math.min(before.length, after.length)
  let start = sharedStart(before, after, shorter)
  let end = sharedEnd(before, after, shorter - start)
  // The shared text is the same in both, so one check covers both texts.
  if (start > 0 && isLeadSurrogate(before.charCodeAt(start - 1))) start--
  if (end > 0 && isTrailSurrogate(before.charCodeAt(before.length - end))) end--
  return {
    start,
    removed: before.length - start - end,
    inserted: after.slice(start, after.length - end),
  }
}
