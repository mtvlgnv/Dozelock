"""Collects brand logos into Logos/logos.json, which ./build.sh --logos shows next to your codes.
They come from Simple Icons. The brands belong to their owners. The Store configuration leaves them out."""
import concurrent.futures, io, json, os, re, tarfile, unicodedata, urllib.request

# Newest first. Older versions still have brands that later ones dropped.
VERSIONS = ["16.42.0", "15.22.0", "13.21.0", "11.15.0", "9.21.0", "6.23.0"]
# Names services use for themselves in their QR codes, where that differs from the brand.
ALIASES = {
    "Amazon Web Services": ["aws", "aws iam", "amazon aws"], "Meta": ["meta business", "meta for developers"],
    "Google": ["google account", "gmail", "google workspace"], "X": ["twitter", "x twitter"], "Microsoft": ["microsoft account", "microsoft entra", "azure ad"],
    "npm": ["npmjs", "npmjs com"], "Epic Games": ["epic"], "Crypto.com": ["crypto com"], "Proton": ["proton account"], "ProtonMail": ["proton mail"],
    "Ubiquiti": ["ubiquiti sso", "ui com"], "GitLab": ["gitlab com"], "PlayStation": ["playstation network", "psn"], "Electronic Arts": ["ea"], "EA": ["electronic arts"],
    "Wise": ["transferwise"], "OVH": ["ovhcloud"], "Expo": ["expo dev"], "OpenAI": ["chatgpt"], "Anthropic": ["claude ai"], "Stripe": ["stripe dashboard"],
}

def plain(name):
    name = unicodedata.normalize("NFKD", name.lower().replace("&", " and ").replace("ß", "ss"))
    name = "".join(c for c in name if not unicodedata.combining(c))
    return " ".join(re.findall(r"\w+", name.replace("_", " ")))

def slug(title):
    title = title.lower().replace("+", "plus").replace(".", "dot").replace("&", "and")
    for a, b in zip("đħıĸŀłßŧø", ["d", "h", "i", "k", "l", "l", "ss", "t", "o"]): title = title.replace(a, b)
    return re.sub(r"[^a-z0-9]", "", unicodedata.normalize("NFD", title))

def spelled_out(path):
    """Writes a shape with every number apart. The Mac's reader trips over arcs like a1 1 0 01.5.5, where two
    one-digit flags run into the next number."""
    count = {"M": 2, "L": 2, "H": 1, "V": 1, "C": 6, "S": 4, "Q": 4, "T": 2, "A": 7, "Z": 0}
    out, at = [], 0
    def skip():
        nonlocal at
        while at < len(path) and path[at] in " ,\t\r\n": at += 1
    while True:
        skip()
        if at >= len(path): return " ".join(out)
        letter, at = path[at], at + 1
        need = count[letter.upper()]
        out.append(letter)
        while need:
            for place in range(need):
                skip()
                found = re.compile(r"[01]" if need == 7 and place in (3, 4) else r"[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?").match(path, at)
                if not found: raise ValueError(f"odd shape at {at}: {path[at:at + 20]}")
                out.append(found[0]); at = found.end()
            skip()
            if at >= len(path) or path[at].isalpha(): break

def fetch(version):
    with urllib.request.urlopen(f"https://registry.npmjs.org/simple-icons/-/simple-icons-{version}.tgz", timeout=60) as reply:
        files = tarfile.open(fileobj=io.BytesIO(reply.read()), mode="r:gz")
    read = lambda m: files.extractfile(m).read().decode()
    listing, shapes = None, {}
    for member in files:
        if not member.isfile(): continue
        name = member.name.split("/", 1)[1]
        if name in ("_data/simple-icons.json", "data/simple-icons.json"): listing = json.loads(read(member))
        elif re.fullmatch(r"icons/[a-z0-9_-]+\.svg", name): shapes[name[6:-4]] = re.search(r' d="([MmLlHhVvCcSsQqTtAaZz0-9eE.,\s+-]+)"', read(member))
    listing = listing["icons"] if isinstance(listing, dict) else listing
    out = {}
    for icon in listing:
        shape = shapes.get(icon.get("slug") or slug(icon["title"]))
        if shape and re.fullmatch(r"[0-9A-Fa-f]{6}", icon["hex"]):
            also = icon.get("aliases", {})
            names = [icon["title"], *also.get("aka", []), *also.get("old", []), *also.get("loc", {}).values()]
            out[plain(icon["title"])] = {"hex": icon["hex"], "path": shape[1], "names": names}
    return out

if __name__ == "__main__":
    os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
    brands = {}
    with concurrent.futures.ThreadPoolExecutor(3) as pool:
        for version, icons in zip(VERSIONS, pool.map(fetch, VERSIONS)):
            fresh = [key for key in icons if key not in brands]
            for key in fresh: brands[key] = icons[key]
            print(f"  {version}: {len(icons)} logos, {len(fresh)} new")
    names, logos = {}, []
    for number, brand in enumerate(brands.values()): logos.append([brand["hex"], spelled_out(brand["path"])])
    # A brand's own title always wins over someone else's alias.
    for number, key in enumerate(brands): names[key] = number
    for title, extra in ALIASES.items():
        if plain(title) in names:
            for name in extra: names.setdefault(plain(name), names[plain(title)])
    for number, brand in enumerate(brands.values()):
        for name in brand["names"]:
            if plain(name): names.setdefault(plain(name), number)
    os.makedirs("Logos", exist_ok=True)
    json.dump({"names": names, "logos": logos}, open("Logos/logos.json", "w"), ensure_ascii=False, separators=(",", ":"))
    print(f"Logos/logos.json: {len(logos)} logos, {len(names)} names, {os.path.getsize('Logos/logos.json') // 1024} KB")
