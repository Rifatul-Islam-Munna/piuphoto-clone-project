import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";

export type BusinessAddress = {
  country: string; line1: string; line2: string; city: string; state: string; postalCode: string;
};
export type BusinessTaxStatus = "registered" | "unregistered";
export const emptyBusinessAddress: BusinessAddress = {
  country: "", line1: "", line2: "", city: "", state: "", postalCode: "",
};

const codes = "AD AE AF AG AI AL AM AO AQ AR AS AT AU AW AX AZ BA BB BD BE BF BG BH BI BJ BL BM BN BO BQ BR BS BT BV BW BY BZ CA CC CD CF CG CH CI CK CL CM CN CO CR CU CV CW CX CY CZ DE DJ DK DM DO DZ EC EE EG EH ER ES ET FI FJ FK FM FO FR GA GB GD GE GF GG GH GI GL GM GN GP GQ GR GS GT GU GW GY HK HM HN HR HT HU ID IE IL IM IN IO IQ IR IS IT JE JM JO JP KE KG KH KI KM KN KP KR KW KY KZ LA LB LC LI LK LR LS LT LU LV LY MA MC MD ME MF MG MH MK ML MM MN MO MP MQ MR MS MT MU MV MW MX MY MZ NA NC NE NF NG NI NL NO NP NR NU NZ OM PA PE PF PG PH PK PL PM PN PR PS PT PW PY QA RE RO RS RU RW SA SB SC SD SE SG SH SI SJ SK SL SM SN SO SR SS ST SV SX SY SZ TC TD TF TG TH TJ TK TL TM TN TO TR TT TV TW TZ UA UG UM US UY UZ VA VC VE VG VI VN VU WF WS YE YT ZA ZM ZW".split(" ");
const names = new Intl.DisplayNames(["en"], { type: "region" });
const countries = codes.map(code => ({ code, name: names.of(code) || code })).sort((a,b) => a.name.localeCompare(b.name));

export default function BusinessBillingFields({ address, onAddress, taxStatus, onTaxStatus, disabled }: {
  address: BusinessAddress;
  onAddress: (address: BusinessAddress) => void;
  taxStatus: BusinessTaxStatus | "";
  onTaxStatus: (status: BusinessTaxStatus) => void;
  disabled: boolean;
}) {
  const update = (key: keyof BusinessAddress, value: string) => onAddress({ ...address, [key]: value });
  const fields = [
    { key: "line1", label: "Street address", autoComplete: "address-line1", required: true, maxLength: 200 },
    { key: "line2", label: "Address line 2 (optional)", autoComplete: "address-line2", required: false, maxLength: 200 },
    { key: "city", label: "City", autoComplete: "address-level2", required: true, maxLength: 100 },
    { key: "state", label: "State / region (if applicable)", autoComplete: "address-level1", required: false, maxLength: 100 },
    { key: "postalCode", label: "Postal / ZIP code (if applicable)", autoComplete: "postal-code", required: false, maxLength: 30 },
  ] as const;
  return (
    <fieldset disabled={disabled} className="space-y-5 border-t border-border pt-6">
      <legend className="sr-only">Business billing and tax details</legend>
      <div>
        <h3 className="font-semibold">Registered billing address</h3>
        <p className="mt-1 text-xs leading-5 text-muted-foreground">Use the address associated with your business. Stripe will confirm it before calculating taxes.</p>
      </div>
      <div className="space-y-2">
        <Label htmlFor="business-country">Billing country</Label>
        <select id="business-country" required autoComplete="country" value={address.country} onChange={e=>update("country",e.target.value)}
          className="flex h-10 w-full rounded-md border border-input bg-background px-3 text-sm focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring disabled:opacity-50">
          <option value="">Select country</option>
          {countries.map(country=><option key={country.code} value={country.code}>{country.name}</option>)}
        </select>
      </div>
      <div className="grid gap-4 sm:grid-cols-2">
        {fields.map(field=>(
          <div key={field.key} className={field.key === "line1" || field.key === "line2" ? "space-y-2 sm:col-span-2" : "space-y-2"}>
            <Label htmlFor={"business-"+field.key}>{field.label}</Label>
            <Input id={"business-"+field.key} required={field.required} autoComplete={field.autoComplete} maxLength={field.maxLength}
              value={address[field.key]} onChange={e=>update(field.key,e.target.value)} />
          </div>
        ))}
      </div>
      <fieldset className="space-y-2 rounded-xl border border-border p-4">
        <legend className="px-1 text-sm font-semibold">VAT / GST / business tax ID</legend>
        <label className="flex cursor-pointer items-start gap-3 rounded-lg p-2 hover:bg-muted/50">
          <input type="radio" className="mt-1 accent-primary" name="businessTaxStatus" value="registered" required checked={taxStatus==="registered"} onChange={()=>onTaxStatus("registered")} />
          <span><span className="block text-sm font-medium">I have a business tax ID</span><span className="block text-xs leading-5 text-muted-foreground">Enter the VAT, GST, BIN or other supported tax ID on Stripe. It will be required where supported.</span></span>
        </label>
        <label className="flex cursor-pointer items-start gap-3 rounded-lg p-2 hover:bg-muted/50">
          <input type="radio" className="mt-1 accent-primary" name="businessTaxStatus" value="unregistered" required checked={taxStatus==="unregistered"} onChange={()=>onTaxStatus("unregistered")} />
          <span><span className="block text-sm font-medium">I do not have a business tax ID</span><span className="block text-xs leading-5 text-muted-foreground">You can still buy the plan. Applicable tax is calculated normally.</span></span>
        </label>
        <p className="border-t border-border pt-3 text-xs leading-5 text-muted-foreground">A business tax ID does not automatically make a purchase tax-free. Stripe calculates the tax based on your location, tax details and applicable rules.</p>
      </fieldset>
    </fieldset>
  );
}
