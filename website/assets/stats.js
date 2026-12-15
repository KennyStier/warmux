// warmux.net/stats/: draws /stats.json (written nightly by warmux-stats).
// Charts are SVG built here, coloured by the stylesheet (the site's
// Content-Security-Policy allows no inline styles).
(function () {
  "use strict";
  var SVG = "http://www.w3.org/2000/svg";
  var DAYS = 60;
  var PLATFORMS = {
    android: "Android", fdroid: "Android (F-Droid)", windows: "Windows",
    flatpak: "Linux (Flatpak)", deb: "Debian / Ubuntu", rpm: "Fedora",
    arch: "Arch Linux", other: "Other"
  };

  function $(id) { return document.getElementById(id); }
  function el(name, attrs, parent) {
    var e = document.createElementNS(SVG, name);
    for (var k in attrs) e.setAttribute(k, attrs[k]);
    if (parent) parent.appendChild(e);
    return e;
  }
  function fmt(n) { return n.toLocaleString("en"); }
  function shortDay(day) {
    var d = new Date(day + "T00:00:00Z");
    return d.toLocaleDateString("en", { month: "short", day: "numeric", timeZone: "UTC" });
  }
  function niceMax(v) {
    if (v <= 4) return 4;
    var p = Math.pow(10, Math.floor(Math.log10(v)));
    var steps = [1, 2, 2.5, 5, 10];
    for (var i = 0; i < steps.length; i++)
      if (steps[i] * p >= v) return steps[i] * p;
    return 10 * p;
  }
  function empty(box, text) {
    box.textContent = "";
    var p = document.createElement("p");
    p.className = "chart-empty";
    p.textContent = text;
    box.appendChild(p);
  }

  // Bars per day; each series is [key, class, label], stacked bottom-up.
  // Days whose values are all null are left out of the chart.
  function dayChart(box, days, series, none) {
    days = days.filter(function (d) {
      return series.some(function (s) { return d[s[0]] !== null && d[s[0]] !== undefined; });
    });
    if (!days.length) { empty(box, none || "No numbers yet."); return; }
    var max = 0;
    days.forEach(function (d) {
      var t = 0;
      series.forEach(function (s) { t += d[s[0]] || 0; });
      max = Math.max(max, t);
    });
    var top = niceMax(max);
    // Drawn at the box's real width, so the labels keep their size on
    // phones (the chart is redrawn when the window is resized)
    var W = Math.max(box.clientWidth || 600, 260), H = 180, L = 30, B = 22, T = 8;
    // At most as wide as a bar of a 30-day chart: a few days stay narrow,
    // from the left
    var bw = (W - L) / Math.max(days.length, 30);
    var svg = el("svg", { viewBox: "0 0 " + W + " " + H, class: "bars" });
    [0, top / 2, top].forEach(function (v) {
      var y = T + (H - T - B) * (1 - v / top);
      el("line", { x1: L, x2: W, y1: y, y2: y, class: "grid" }, svg);
      var t = el("text", { x: L - 6, y: y + 4, class: "axis", "text-anchor": "end" }, svg);
      t.textContent = fmt(v);
    });
    days.forEach(function (d, i) {
      var x = L + i * bw + bw * 0.15, w = Math.max(bw * 0.7, 1);
      var base = H - B, tip = [shortDay(d.day)];
      series.forEach(function (s) {
        var v = d[s[0]] || 0;
        if (s[2]) tip.push(s[2] + ": " + fmt(v));
        if (!v) return;
        var h = (H - T - B) * v / top;
        el("rect", { x: x, y: base - h, width: w, height: h, rx: Math.min(2, w / 3), class: s[1] }, svg);
        base -= h;
      });
      var hit = el("rect", { x: L + i * bw, y: T, width: bw, height: H - T - B, class: "hit" }, svg);
      el("title", {}, hit).textContent = tip.join("\n");
    });
    var first = el("text", { x: L, y: H - 6, class: "axis", "text-anchor": "start" }, svg);
    first.textContent = shortDay(days[0].day);
    if (days.length >= 8) {
      var last = el("text", { x: L + days.length * bw, y: H - 6, class: "axis", "text-anchor": "end" }, svg);
      last.textContent = shortDay(days[days.length - 1].day);
    }
    box.textContent = "";
    box.appendChild(svg);
  }

  // Horizontal bars: rows of [label, value], longest first
  function hbars(box, rows) {
    rows = rows.filter(function (r) { return r[1] > 0; });
    if (!rows.length) { empty(box, "No downloads counted yet."); return; }
    var max = Math.max.apply(null, rows.map(function (r) { return r[1]; }));
    box.textContent = "";
    rows.forEach(function (r) {
      var row = document.createElement("div");
      row.className = "hbar";
      var name = document.createElement("span");
      name.className = "hbar-name";
      name.textContent = r[0];
      var svg = el("svg", { viewBox: "0 0 100 10", preserveAspectRatio: "none", class: "hbar-track" });
      el("rect", { x: 0, y: 0, width: Math.max(100 * r[1] / max, 1), height: 10, rx: 2, class: "bar-dl" }, svg);
      var val = document.createElement("span");
      val.className = "hbar-value";
      val.textContent = fmt(r[1]);
      row.appendChild(name); row.appendChild(svg); row.appendChild(val);
      box.appendChild(row);
    });
  }

  var shown = null;
  function draw(data) {
    shown = data;
    var t = data.totals;
    $("t-players").textContent = fmt(t.players);
    $("t-battles").textContent = fmt(t.battles);
    $("t-battles-label").textContent = "battles since " + shortDay(data.battles_since);
    $("t-downloads").textContent = fmt(t.downloads);
    $("battles-note").textContent = "Started on Public Battle each day, counted since " +
      shortDay(data.battles_since) + ".";

    var days = data.days.slice(-DAYS).map(function (d) {
      return {
        day: d.day,
        new_players: d.new_players,
        returning: d.players - d.new_players,
        battles: d.battles,
        github: d.github_downloads,
        fdroid: d.fdroid_downloads
      };
    });
    dayChart($("chart-players"), days,
      [["new_players", "bar-new", "First time"], ["returning", "bar-back", "Returning"]]);
    var soon = "The first day shows here after it's counted, tonight (UTC).";
    dayChart($("chart-battles"), days, [["battles", "bar-battle", "Battles"]], soon);
    dayChart($("chart-downloads"), days,
      [["github", "bar-dl", "GitHub"], ["fdroid", "bar-fdroid", "F-Droid"]], soon);

    var plats = Object.keys(t.by_platform).map(function (k) {
      return [PLATFORMS[k] || k, t.by_platform[k]];
    }).sort(function (a, b) { return b[1] - a[1]; });
    hbars($("by-platform"), plats);
    hbars($("by-release"), t.by_release.slice().reverse().map(function (r) {
      return [r.release, r.downloads];
    }));

    $("updated").textContent = "Last updated " + new Date(data.updated).toLocaleString("en",
      { dateStyle: "medium", timeStyle: "short", timeZone: "UTC" }) + " UTC.";
  }

  var resizing = null;
  window.addEventListener("resize", function () {
    if (!shown) return;
    clearTimeout(resizing);
    resizing = setTimeout(function () { draw(shown); }, 150);
  });

  fetch("/stats.json", { cache: "no-cache" })
    .then(function (r) { if (!r.ok) throw new Error(r.status); return r.json(); })
    .then(draw)
    .catch(function () {
      ["chart-players", "chart-battles", "chart-downloads"].forEach(function (id) {
        empty($(id), "The numbers aren't available right now. They are counted every night.");
      });
    });
})();
