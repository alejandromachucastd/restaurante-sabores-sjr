import { Injectable, computed, inject, signal } from '@angular/core';
import { NavigationEnd, Router } from '@angular/router';
import { toSignal } from '@angular/core/rxjs-interop';
import { filter, map, startWith } from 'rxjs';

export interface TableContext {
  /** Table number parsed from the QR URL, or null when the page is not in table mode. */
  number: number | null;
  /** True when `?mesa=N` (or `?table=N`) is present and valid. */
  isTableMode: boolean;
}

const MIN_TABLE = 1;
const MAX_TABLE = 50;

/**
 * Pure parser. Accepts either a query string or a full router URL.
 */
export function parseTableContext(search: string): TableContext {
  let query = search;
  const qIndex = query.indexOf('?');
  if (qIndex >= 0) query = query.slice(qIndex + 1);
  const hashIndex = query.indexOf('#');
  if (hashIndex >= 0) query = query.slice(0, hashIndex);
  const params = new URLSearchParams(query.startsWith('?') ? query.slice(1) : query);

  const raw = params.get('mesa') ?? params.get('table');
  const parsed = Number(raw);
  const number =
    raw !== null && Number.isInteger(parsed) && parsed >= MIN_TABLE && parsed <= MAX_TABLE
      ? parsed
      : null;

  return { number, isTableMode: number !== null };
}

/**
 * Reads the table number from the QR URL. The public menu is informational:
 * the table is only a read-only label and the waiter takes the order from the
 * staff panel, so there is no table status to poll here.
 */
@Injectable({ providedIn: 'root' })
export class TableContextService {
  private readonly router = inject(Router, { optional: true });

  private readonly url = this.router
    ? toSignal(
        this.router.events.pipe(
          filter((event): event is NavigationEnd => event instanceof NavigationEnd),
          map((event) => event.urlAfterRedirects),
          startWith(this.router.url),
        ),
        { initialValue: this.router.url },
      )
    : signal(typeof window !== 'undefined' ? window.location.href : '/');

  readonly context = computed(() => parseTableContext(this.url() ?? ''));
  readonly tableNumber = computed(() => this.context().number);
  readonly isTableMode = computed(() => this.context().isTableMode);

  /** `?demo=1` renders the bundled menu JSON instead of the live database menu. */
  readonly demoMode = computed(() => {
    const query = (this.url() ?? '').split('?')[1]?.split('#')[0] ?? '';
    return new URLSearchParams(query).get('demo') === '1';
  });
}
