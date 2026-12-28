/** A folder the user picked, where the app may write files. */
export type SaveFolder = FileSystemDirectoryHandle;

type DirectoryPicker = (options: { id: string; mode: 'readwrite' }) => Promise<SaveFolder>;

/** The folder picker of the browser, or null where the browser has none. */
export function folderPicker(): (() => Promise<SaveFolder | null>) | null {
  const pick = (window as unknown as { showDirectoryPicker?: DirectoryPicker }).showDirectoryPicker;
  if (!pick) {
    return null;
  }
  return async () => {
    try {
      return await pick.call(window, { id: 'backup', mode: 'readwrite' });
    } catch (err) {
      if (err instanceof DOMException && err.name === 'AbortError') {
        return null;
      }
      throw err;
    }
  };
}

/** Writes data to a new file of the folder. */
export async function saveInFolder(folder: SaveFolder, name: string, data: Uint8Array): Promise<void> {
  const file = await (await folder.getFileHandle(name, { create: true })).createWritable();
  await file.write(data as BlobPart);
  await file.close();
}
