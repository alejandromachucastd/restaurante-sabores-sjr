import { Injectable, computed, inject, signal } from '@angular/core';
import { toObservable, toSignal } from '@angular/core/rxjs-interop';
import { of, switchMap } from 'rxjs';
import { Category, Dish, MenuData } from '../models';
import { loadJsonSignal } from './data-loader';
import { SupabaseService } from './supabase.service';
import { TableContextService } from './table-context.service';

const EMPTY_MENU: MenuData = { categories: [], items: [] };

@Injectable({ providedIn: 'root' })
export class MenuService {
  private readonly supabase = inject(SupabaseService);
  private readonly table = inject(TableContextService);
  private readonly data = loadJsonSignal<MenuData>('menu.json', EMPTY_MENU);
  private readonly remote = toSignal(
    toObservable(this.table.demoMode).pipe(
      switchMap((demoMode) => (demoMode ? of(null) : this.supabase.menuData$())),
    ),
    { initialValue: null },
  );

  private readonly resolvedData = computed(() => this.remote() ?? this.data());

  readonly loaded = computed(() => this.resolvedData() !== null);

  readonly categories = computed<Category[]>(() =>
    [...(this.resolvedData()?.categories ?? [])].sort((a, b) => a.order - b.order),
  );

  readonly items = computed<Dish[]>(() => this.resolvedData()?.items ?? []);

  readonly featured = computed<Dish[]>(() => this.items().filter((d) => d.featured));

  /** Dish currently open in the detail modal. */
  readonly selectedDish = signal<Dish | null>(null);

  itemsByCategory(categoryId: string): Dish[] {
    return this.items().filter((d) => d.categoryId === categoryId);
  }

  countByCategory(categoryId: string): number {
    return this.itemsByCategory(categoryId).length;
  }

  categoryById(id: string): Category | undefined {
    return this.categories().find((c) => c.id === id);
  }

  categoryName(id: string): string {
    return this.categoryById(id)?.name ?? '';
  }

  openDish(dish: Dish): void {
    this.selectedDish.set(dish);
  }

  closeDish(): void {
    this.selectedDish.set(null);
  }
}
