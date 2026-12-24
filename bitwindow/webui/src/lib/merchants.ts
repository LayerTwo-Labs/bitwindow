export type ChainMerchant = { name: string; description: string; url: string };

export const chainMerchants: ChainMerchant[] = [
  { name: 'BitRefill', description: 'Buy gift cards and mobile top-ups with Bitcoin', url: 'https://bitrefill.com' },
  { name: 'Shopify via BTCPay', description: 'E-commerce platform with Bitcoin payment integration', url: 'https://btcpayserver.org/shopify' },
  { name: 'Bare Bitcoin', description: 'Buy Bitcoin, but only if you live in Norway', url: 'https://barebitcoin.no' },
  { name: 'River', description: 'Buy Bitcoin, but only if you live in USA', url: 'https://river.com' },
];
