function skyAt(milliseconds, latitude, longitude, elevation, stars) {
    const observer = new Astronomy.Observer(latitude, longitude, elevation);
    const at = new Date(milliseconds);
    const result = [];
    function add(key, name, type) {
        const eq = Astronomy.Equator(key, at, observer, true, true);
        const hor = Astronomy.Horizon(at, observer, eq.ra, eq.dec, "normal");
        if (hor.altitude > 0) result.push([name, type, hor.azimuth, hor.altitude]);
    }
    const bodies = {Moon:"Lua", Sun:"Sol", Venus:"Vênus", Jupiter:"Júpiter", Mars:"Marte",
        Saturn:"Saturno", Mercury:"Mercúrio", Uranus:"Urano", Neptune:"Netuno"};
    for (const key of Object.keys(bodies)) add(key, bodies[key], key==="Moon" || key==="Sun" ? "astro" : "planeta");
    for (const [name, ra, dec] of stars) {
        // Catalog stars are treated at effectively infinite distance for this phone HUD.
        Astronomy.DefineStar("Star1", ra, dec, 1000000);
        add("Star1", name, "estrela");
    }
    return result;
}
