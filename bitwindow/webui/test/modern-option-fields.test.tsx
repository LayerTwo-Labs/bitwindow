import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, describe, expect, it } from 'vitest';
import { OptionFields } from '@/components/modern/option-fields';

afterEach(cleanup);

function Harness({ start }: { start: string[] }) {
  const [labels, setLabels] = useState(start);
  return (
    <>
      <OptionFields
        labels={labels}
        onChange={(index, label) => setLabels(labels.map((l, i) => (i === index ? label : l)))}
        onAdd={() => setLabels([...labels, ''])}
        onRemove={(index) => setLabels(labels.filter((_, i) => i !== index))}
      />
      <output>{labels.join('|')}</output>
    </>
  );
}

describe('OptionFields', () => {
  it('gives each label its own field, and a label can hold a comma', () => {
    render(<Harness start={['', '']} />);
    fireEvent.change(screen.getByPlaceholderText('Option 1'), { target: { value: 'Red, dark' } });
    fireEvent.change(screen.getByPlaceholderText('Option 2'), { target: { value: 'Blue' } });
    expect(screen.getByRole('status').textContent).toBe('Red, dark|Blue');
  });

  it('shows remove buttons only above two labels', () => {
    render(<Harness start={['Red', 'Green']} />);
    expect(screen.queryByRole('button', { name: 'Remove Option' })).toBeNull();

    fireEvent.click(screen.getByRole('button', { name: 'Add Option' }));
    expect(screen.getByPlaceholderText('Option 3')).toBeTruthy();
    expect(screen.getAllByRole('button', { name: 'Remove Option' })).toHaveLength(3);

    fireEvent.click(screen.getAllByRole('button', { name: 'Remove Option' })[0]);
    expect(screen.getByRole('status').textContent).toBe('Green|');
    expect(screen.queryByRole('button', { name: 'Remove Option' })).toBeNull();
  });
});
