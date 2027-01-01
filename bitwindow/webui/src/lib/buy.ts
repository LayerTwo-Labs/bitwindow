/** The SideShift page that swaps BTC to ECX and pays to address. */
export function buyUrl(address: string): string {
  const url = new URL('https://sideshift.ai/btc/ecx');
  url.searchParams.set('settleAddress', address);
  return url.toString();
}
