import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it } from 'vitest';
import { EditRow } from '@/components/modern/edit-row';

afterEach(cleanup);

function Fee() {
  const [value, setValue] = useState('0.0001');
  return <EditRow label="Mainchain Fee" value={value} onChange={setValue} shown={value === '' ? null : `${value} BTC`} />;
}

describe('EditRow', () => {
  it('shows the value, opens a field on a tap and closes it on blur', () => {
    render(<Fee />);
    fireEvent.click(screen.getByRole('button', { name: 'Edit Mainchain Fee' }));
    const field = screen.getByLabelText('Mainchain Fee');
    fireEvent.change(field, { target: { value: '0,0002' } });
    expect((field as HTMLInputElement).value).toBe('0.0002');
    fireEvent.blur(field);
    expect(screen.getByRole('button', { name: 'Edit Mainchain Fee' }).textContent).toBe('0.0002 BTC');
  });

  it('keeps the field open while the value has no shown form', () => {
    render(<Fee />);
    fireEvent.click(screen.getByRole('button', { name: 'Edit Mainchain Fee' }));
    const field = screen.getByLabelText('Mainchain Fee');
    fireEvent.change(field, { target: { value: '' } });
    fireEvent.blur(field);
    expect(screen.getByLabelText('Mainchain Fee')).toBeTruthy();
  });
});
