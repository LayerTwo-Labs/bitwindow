import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import { BulletLines } from '@/components/modern/lines';

afterEach(cleanup);

describe('BulletLines', () => {
  it('shows each line as a list item after a dot', () => {
    render(<BulletLines lines={['First line', 'Second line']} />);
    const items = screen.getAllByRole('listitem');
    expect(items.map((item) => item.textContent)).toEqual(['•First line', '•Second line']);
  });
});
