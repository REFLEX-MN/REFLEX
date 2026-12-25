// Keep in sync with Android ExternalLinkPolicy. Derive the label from the
// target app so a provider-supplied name cannot misidentify a bank.
const banks = new Map([
  ["ardapp", "Ard App"], ["arigbank", "Arig Bank"], ["bogdbank", "Bogd Bank"],
  ["capitronbank", "Capitron Bank"], ["ckbank", "CK Bank"], ["golomt", "Golomt Bank"],
  ["golomtbank", "Golomt Bank"], ["happypay", "Happy Pay"], ["hipay", "HiPay"],
  ["khanbank", "Khan Bank"], ["mbank", "M Bank"], ["monpay", "MonPay"],
  ["mostmoney", "Most Money"], ["nibank", "NI Bank"], ["pocket", "Pocket"],
  ["qpay", "QPay Wallet"], ["qpaywallet", "QPay Wallet"], ["socialpay", "Social Pay"],
  ["statebank", "State Bank"], ["tdb", "TDB Bank"], ["tdbbank", "TDB Bank"],
  ["tdbmbank", "TDB Bank"], ["tdbonline", "TDB Bank"], ["toki", "Toki"],
  ["transbank", "Trans Bank"], ["xacbank", "XacBank"],
]);

export function bankName(link: string) {
  const scheme = /^([a-z]+):\/\/\S+$/i.exec(link)?.[1];
  if (!scheme) return undefined;
  try {
    const url = new URL(link);
    return banks.get(url.protocol.slice(0,-1));
  } catch {
    return undefined;
  }
}
