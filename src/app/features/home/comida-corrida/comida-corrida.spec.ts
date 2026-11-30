import { signal } from '@angular/core';
import { TestBed } from '@angular/core/testing';
import { ComidaCorridaService } from '../../../core/services/comida-corrida.service';
import { WhatsappService } from '../../../core/services/whatsapp.service';
import { ComidaCorrida } from './comida-corrida';

const value = {
  title: 'Comida Corrida',
  subtitle: 'Sabores de la casa',
  price: 130,
  includes: ['Sopa del día', 'Un guiso a elegir', 'Guarnición', 'Agua del día', 'Postre'],
  note: 'El guiso cambia cada día.',
  image: 'assets/images/menu/comida-corrida.jpg',
  guisos: [
    { id: 'cecina', name: 'Cecina' },
    { id: 'carne-enchilada', name: 'Carne enchilada', note: 'Bistec de puerco' },
  ],
};

function setup() {
  TestBed.configureTestingModule({
    imports: [ComidaCorrida],
    providers: [
      { provide: ComidaCorridaService, useValue: { value: signal(value) } },
      {
        provide: WhatsappService,
        useValue: { ready: signal(true), comidaCorridaInquiryUrl: () => 'https://wa.me/521' },
      },
    ],
  });

  const fixture = TestBed.createComponent(ComidaCorrida);
  fixture.detectChanges();
  return fixture;
}

describe('ComidaCorrida', () => {
  it('presents the daily package without an add-to-cart control', () => {
    const fixture = setup();
    const text = fixture.nativeElement.textContent as string;

    expect(text).toContain('$130');
    expect(text).toContain('Cecina');
    expect(text).toContain('Carne enchilada');
    expect(text).toContain('tu mesero toma la comanda');
    expect(fixture.nativeElement.querySelector('#cc-guiso')).toBeNull();
    expect(fixture.nativeElement.querySelector('.cc__add')).toBeNull();
  });

  it('sends menu questions to WhatsApp', () => {
    const fixture = setup();
    const cta = fixture.nativeElement.querySelector('.cc__cta') as HTMLAnchorElement;

    expect(cta.getAttribute('href')).toBe('https://wa.me/521');
  });
});
