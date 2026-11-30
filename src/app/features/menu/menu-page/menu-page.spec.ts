import { signal } from '@angular/core';
import { TestBed } from '@angular/core/testing';
import { provideRouter } from '@angular/router';
import { Category, Dish } from '../../../core/models';
import { ComidaCorridaService } from '../../../core/services/comida-corrida.service';
import { MenuService } from '../../../core/services/menu.service';
import { RestaurantService } from '../../../core/services/restaurant.service';
import { TableContextService } from '../../../core/services/table-context.service';
import { WhatsappService } from '../../../core/services/whatsapp.service';
import { MenuPage } from './menu-page';

const category: Category = {
  id: 'sopas',
  name: 'Sopas',
  description: 'Caldos de la casa',
  image: '',
  order: 1,
};

const dish: Dish = {
  id: 'pozole',
  name: 'Pozole Artesanal',
  description: 'Verde, blanco o rojo.',
  price: 110,
  categoryId: 'sopas',
  image: 'assets/images/gallery/pozole-cazuelas.jpg',
  featured: false,
  available: true,
};

function setup(tableNumber: number | null) {
  TestBed.configureTestingModule({
    imports: [MenuPage],
    providers: [
      provideRouter([]),
      {
        provide: TableContextService,
        useValue: {
          isTableMode: signal(tableNumber !== null),
          tableNumber: signal(tableNumber),
          demoMode: signal(true),
        },
      },
      {
        provide: MenuService,
        useValue: {
          loaded: signal(true),
          categories: signal([category]),
          items: signal([dish]),
          countByCategory: () => 1,
          categoryName: () => category.name,
          openDish: () => undefined,
        },
      },
      { provide: RestaurantService, useValue: { name: signal('SABORES') } },
      {
        provide: ComidaCorridaService,
        useValue: { value: signal(null), loaded: signal(false) },
      },
      {
        provide: WhatsappService,
        useValue: { ready: signal(false), comidaCorridaInquiryUrl: () => '' },
      },
    ],
  });

  const fixture = TestBed.createComponent(MenuPage);
  fixture.detectChanges();
  return fixture;
}

describe('MenuPage as an informational catalog', () => {
  it('lists the dishes without any ordering controls', () => {
    const fixture = setup(null);
    const text = fixture.nativeElement.textContent as string;

    expect(text).toContain('Pozole Artesanal');
    expect(fixture.nativeElement.querySelector('.menu-page__cart')).toBeNull();
    expect(fixture.nativeElement.querySelector('.menu-page__cart-bar')).toBeNull();
    expect(fixture.nativeElement.querySelector('app-cart-drawer')).toBeNull();
    expect(text).not.toContain('Carrito');
  });

  it('shows the table from the QR only as a read-only label', () => {
    const fixture = setup(4);
    const chip = fixture.nativeElement.querySelector('.menu-page__table') as HTMLElement;

    expect(chip.tagName).toBe('P');
    expect(chip.textContent).toContain('Mesa 4');
  });

  it('omits the table label when the menu is opened without a QR', () => {
    const fixture = setup(null);
    expect(fixture.nativeElement.querySelector('.menu-page__table')).toBeNull();
  });
});
