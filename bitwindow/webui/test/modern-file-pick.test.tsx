import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { useFilePicker } from '@/components/modern/file-pick';

function Probe({ onFile }: { onFile: (file: File) => void }) {
  const { open, input } = useFilePicker(onFile, 'Signed file');
  return (
    <>
      <button type="button" onClick={open}>
        Choose
      </button>
      {input}
    </>
  );
}

afterEach(cleanup);

describe('useFilePicker', () => {
  it('opens the input and gives the picked file', () => {
    const onFile = vi.fn();
    render(<Probe onFile={onFile} />);
    const input = screen.getByLabelText<HTMLInputElement>('Signed file');
    const click = vi.spyOn(input, 'click');
    fireEvent.click(screen.getByRole('button', { name: 'Choose' }));
    expect(click).toHaveBeenCalled();
    const file = new File(['x'], 'a.psbt');
    fireEvent.change(input, { target: { files: [file] } });
    expect(onFile).toHaveBeenCalledWith(file);
  });
});
