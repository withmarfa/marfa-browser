import type { WikiLinkPresentation } from '@withmarfa/inkkit'
import type { LinkRef } from './bridge'

/** Asks the app whether each of these links of the item names no item. */
export type AskLinks = (item: string, links: LinkRef[]) => Promise<boolean[] | null>

/** Decoded names can coincide even when Marfa bound the authored spellings separately. */
function keyOf(link: LinkRef): string {
  return link.raw
}

/**
 * What the page knows of the items its links name: whether they exist, so InkKit can draw a link to a missing item
 * differently. InkKit asks about each link as it draws it and wants the answer at once (`WikiLinkAdapter.resolve`),
 * but only the app can tell, and not at once. So an unknown link is drawn as a live one; the links of one pass over
 * the item go to the app together; and a link is drawn again only when an answer changes how it looks. The answers
 * belong to the item on the page and are asked again when the app says its items changed, keeping the old ones until
 * the new arrive so a link does not flicker.
 */
export class ItemLinkStatus {
  private item = ''
  private readonly links = new Map<string, LinkRef>()
  private readonly readings = new Map<string, boolean>()
  private readonly asking = new Set<string>()
  /** The number of the latest request that named each link, so a slower earlier answer cannot replace a newer one. */
  private readonly requests = new Map<string, number>()
  private requested = 0
  private queue = new Set<string>()
  private scheduled = false
  /** Changes with the item on the page and when the page ends, so a late answer for either is dropped. */
  private epoch = 0

  constructor(
    private readonly ask: AskLinks,
    /** Draws the links to these targets again, after answers that change how one looks. */
    private readonly redraw: (targets: string[]) => void,
  ) {}

  /** What InkKit draws for the link: `missing` once the app has said so, or nothing. */
  status(link: LinkRef, item: string): ({ missing?: boolean } & WikiLinkPresentation) | undefined {
    if (item !== this.item) this.reset(item)
    if (!link.target) return undefined
    const key = keyOf(link)
    const known = this.readings.get(key)
    if (known === undefined) {
      if (!this.asking.has(key)) this.want(key, link)
      return undefined
    }
    return known ? { missing: true } : undefined
  }

  /** The app's items changed, so every answer is asked for again. */
  refresh(): void {
    for (const key of [...this.readings.keys(), ...this.asking]) {
      const link = this.links.get(key)
      if (link) this.want(key, link)
    }
  }

  /** The page is going; nothing more is sent or drawn. */
  end(): void {
    this.reset('')
  }

  private reset(item: string): void {
    this.item = item
    this.epoch++
    this.links.clear()
    this.readings.clear()
    this.asking.clear()
    this.requests.clear()
    this.queue = new Set()
  }

  private want(key: string, link: LinkRef): void {
    this.links.set(key, link)
    this.queue.add(key)
    if (this.scheduled) return
    this.scheduled = true
    // Every link of an item is drawn in one pass, so the links wanted by then go in one request.
    queueMicrotask(() => this.send())
  }

  private send(): void {
    this.scheduled = false
    const keys = [...this.queue]
    this.queue = new Set()
    if (keys.length === 0) return
    const { item, epoch } = this
    const request = ++this.requested
    const asked: LinkRef[] = []
    for (const key of keys) {
      const link = this.links.get(key)
      if (!link) continue
      this.asking.add(key)
      this.requests.set(key, request)
      asked.push(link)
    }
    void this.ask(item, asked).then(
      (answers) => this.take(asked.map(keyOf), answers, epoch, request),
      () => this.take(asked.map(keyOf), null, epoch, request),
    )
  }

  private take(keys: string[], answers: boolean[] | null, epoch: number, request: number): void {
    if (epoch !== this.epoch) return
    const changed = new Set<string>()
    for (const [index, key] of keys.entries()) {
      // A link asked again since is still being asked, and its newer answer is the one to take.
      if (this.requests.get(key) !== request) continue
      this.asking.delete(key)
      const missing = answers?.[index]
      if (missing === undefined) continue
      // A link never answered was drawn as a live one.
      if ((this.readings.get(key) ?? false) !== missing) {
        const link = this.links.get(key)
        if (link) changed.add(link.target)
      }
      this.readings.set(key, missing)
    }
    if (changed.size > 0) this.redraw([...changed])
  }
}
