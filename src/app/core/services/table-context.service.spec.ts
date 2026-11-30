import { TestBed } from '@angular/core/testing';
import { Router } from '@angular/router';
import { EMPTY } from 'rxjs';
import { TableContextService, parseTableContext } from './table-context.service';

describe('parseTableContext', () => {
  it('returns no table when mesa is missing or invalid', () => {
    expect(parseTableContext('').isTableMode).toBeFalse();
    expect(parseTableContext('?mesa=abc').isTableMode).toBeFalse();
    expect(parseTableContext('?mesa=0').isTableMode).toBeFalse();
    expect(parseTableContext('?mesa=51').isTableMode).toBeFalse();
  });

  it('reads the table number from the QR URL', () => {
    const ctx = parseTableContext('?mesa=3');
    expect(ctx.number).toBe(3);
    expect(ctx.isTableMode).toBeTrue();
  });

  it('accepts table alias', () => {
    const ctx = parseTableContext('?table=7');
    expect(ctx.number).toBe(7);
    expect(ctx.isTableMode).toBeTrue();
  });

  it('parses a full router URL', () => {
    expect(parseTableContext('/menu?mesa=3').number).toBe(3);
  });
});

describe('TableContextService', () => {
  function setup(url: string): TableContextService {
    TestBed.resetTestingModule();
    TestBed.configureTestingModule({
      providers: [{ provide: Router, useValue: { url, events: EMPTY } }],
    });
    return TestBed.inject(TableContextService);
  }

  it('exposes the QR table as read-only context', () => {
    const table = setup('/menu?mesa=4');
    expect(table.tableNumber()).toBe(4);
    expect(table.isTableMode()).toBeTrue();
    expect(table.demoMode()).toBeFalse();
  });

  it('leaves the menu without a table when there is no QR', () => {
    const table = setup('/menu');
    expect(table.tableNumber()).toBeNull();
    expect(table.isTableMode()).toBeFalse();
  });

  it('keeps the demo flag for the bundled menu JSON', () => {
    expect(setup('/menu?mesa=4&demo=1').demoMode()).toBeTrue();
    expect(setup('/menu').demoMode()).toBeFalse();
  });
});
