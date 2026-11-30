import { Injectable } from '@angular/core';
import { defer, from, Observable, of } from 'rxjs';
import { catchError, map, shareReplay, switchMap } from 'rxjs/operators';
import { Category, Dish, MenuData } from '../models';
import { isSupabaseConfigured, SUPABASE_CONFIG } from '../infrastructure/supabase-config';

interface RemoteCategory {
  id: string;
  name: string;
  description: string;
  image: string | null;
  sort_order: number;
}

interface RemoteDish {
  id: string;
  category_id: string;
  name: string;
  description: string;
  price: number;
  image: string | null;
  featured: boolean;
  available: boolean;
  tags: string[];
  note: string | null;
}

@Injectable({ providedIn: 'root' })
export class SupabaseService {
  readonly configured = isSupabaseConfigured();
  private readonly client$ = defer(() =>
    from(import('@supabase/supabase-js')).pipe(
      map(({ createClient }) => createClient(SUPABASE_CONFIG.url, SUPABASE_CONFIG.anonKey)),
    ),
  ).pipe(shareReplay({ bufferSize: 1, refCount: false }));

  menuData$(): Observable<MenuData | null> {
    if (!this.configured) return of(null);

    return this.client$
      .pipe(
        switchMap((client) =>
          from(
            Promise.all([
              client
                .from('menu_categories')
                .select('id,name,description,image,sort_order')
                .eq('active', true)
                .order('sort_order'),
              client
                .from('menu_items')
                .select('id,category_id,name,description,price,image,featured,available,tags,note')
                .eq('available', true),
            ]),
          ),
        ),
      )
      .pipe(
        map(([categoriesResult, itemsResult]) => {
          if (categoriesResult.error || itemsResult.error) return null;
          const categories = (categoriesResult.data ?? []) as RemoteCategory[];
          const items = (itemsResult.data ?? []) as RemoteDish[];
          if (!categories.length) return null;
          return {
            categories: categories.map(toCategory),
            items: items.map(toDish),
          };
        }),
        catchError(() => of(null)),
      );
  }
}

function toCategory(category: RemoteCategory): Category {
  return {
    id: category.id,
    name: category.name,
    description: category.description,
    image: category.image ?? '',
    order: category.sort_order,
  };
}

function toDish(dish: RemoteDish): Dish {
  return {
    id: dish.id,
    name: dish.name,
    description: dish.description,
    price: Number(dish.price),
    categoryId: dish.category_id,
    image: dish.image ?? '',
    featured: dish.featured,
    available: dish.available,
    tags: dish.tags as Dish['tags'],
    note: dish.note ?? undefined,
  };
}
