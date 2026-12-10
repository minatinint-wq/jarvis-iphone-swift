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

let orbitRecord;
function loadISS(record, now) {
    const epoch = Date.parse(String(record.EPOCH).replace(/Z?$/, "Z"));
    if (Number(record.NORAD_CAT_ID) !== 25544 || !Number.isFinite(epoch) ||
        Math.abs(now - epoch) > 3 * 86400000 || !(record.MEAN_MOTION > 0)) return false;
    orbitRecord = satellite.json2satrec(record);
    return orbitRecord.error === 0;
}

function issAt(time, lat, lon, meters) {
    if (!orbitRecord) return null;
    const date = new Date(time);
    const state = satellite.propagate(orbitRecord, date);
    if (!state || !state.position) return null;
    const radians = Math.PI / 180;
    const observer = {latitude: lat * radians, longitude: lon * radians, height: meters / 1000};
    const position = satellite.eciToEcf(state.position, satellite.gstime(date));
    const look = satellite.ecfToLookAngles(observer, position);
    return [look.azimuth / radians, look.elevation / radians, look.rangeSat];
}

// First geometric horizon crossing, refined to a second. Daylight and cloud
// cover affect naked-eye visibility even when the station is above the horizon.
function nextISSPass(time, lat, lon, meters) {
    const step = 60000;
    for (let t = time + step; t <= time + 36 * 3600000; t += step) {
        const at = issAt(t,lat,lon,meters);
        if (!at) return null;
        if (at[1] <= 0) continue;
        let low = t-step, high = t;
        while (high-low > 1000) {
            const mid = (low+high)/2;
            if (issAt(mid,lat,lon,meters)[1] > 0) high=mid;
            else low=mid;
        }
        return high;
    }
    return null;
}
