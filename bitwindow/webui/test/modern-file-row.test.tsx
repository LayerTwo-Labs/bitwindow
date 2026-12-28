import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { FileRow } from '@/components/modern/file-row';

afterEach(cleanup);

const pick = (file: File) => fireEvent.change(screen.getByLabelText('Import File'), { target: { files: [file] } });

describe('FileRow', () => {
  it('gives the name and the text of the picked file', async () => {
    const onFile = vi.fn();
    render(<FileRow icon="upload" title="Import File" subtitle="A key file" accept=".txt" onFile={onFile} onError={vi.fn()} />);
    const click = vi.spyOn(screen.getByLabelText('Import File') as HTMLInputElement, 'click');
    fireEvent.click(screen.getByRole('button', { name: 'Import File A key file' }));
    expect(click).toHaveBeenCalledOnce();
    pick(new File(['xpub123'], 'key.txt'));
    await waitFor(() => expect(onFile).toHaveBeenCalledWith({ name: 'key.txt', text: 'xpub123' }));
  });

  it('gives the reason when the file cannot be read', async () => {
    const onError = vi.fn();
    render(<FileRow icon="upload" title="Import File" accept=".txt" onFile={vi.fn()} onError={onError} />);
    const file = new File(['x'], 'bad.txt');
    file.text = () => Promise.reject(new Error('gone'));
    pick(file);
    await waitFor(() => expect(onError).toHaveBeenCalledWith('Could not read the file: gone'));
  });

  it('dims the row when disabled', () => {
    render(<FileRow icon="upload" title="Import File" accept=".txt" onFile={vi.fn()} onError={vi.fn()} disabled />);
    expect(screen.queryByRole('button', { name: 'Import File' })).toBeNull();
  });
});
