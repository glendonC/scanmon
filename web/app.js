(function () {
  "use strict";

  var DEFAULT_DOWNLOAD_URL =
    "https://github.com/glendonC/scanmon/releases/latest";
  var THEME_STORAGE_KEY = "scanmon-theme";

  var SPECIMENS = [
    {
      tag: "SCAN // 01",
      object: "Ceramic Mug",
      creature: "Mugling",
      trait: "Porcelain / Steam Dash",
    },
    {
      tag: "SCAN // 02",
      object: "Desk Lamp",
      creature: "Luxhopper",
      trait: "Brushed Steel / Flash Hop",
    },
    {
      tag: "SCAN // 03",
      object: "Sneaker",
      creature: "Stridekin",
      trait: "Canvas / Turf Kick",
    },
  ];

  var cfg = window.SCANMON_CONFIG || {};

  function sanitizeHref(raw, fallback) {
    if (typeof raw !== "string") return fallback;
    var trimmed = raw.trim();
    if (!trimmed) return fallback;
    if (trimmed.startsWith("#") || trimmed.startsWith("/")) return trimmed;
    try {
      var parsed = new URL(trimmed);
      if (parsed.protocol === "https:" || parsed.protocol === "http:") {
        return parsed.toString();
      }
    } catch (_err) {
      return fallback;
    }
    return fallback;
  }

  function normalizeSupabaseBase(raw) {
    if (typeof raw !== "string") return "";
    var trimmed = raw.trim().replace(/\/+$/, "");
    if (!trimmed) return "";
    try {
      var parsed = new URL(trimmed);
      if (parsed.protocol === "https:") return trimmed;
      if (
        parsed.protocol === "http:" &&
        (parsed.hostname === "localhost" || parsed.hostname === "127.0.0.1")
      ) {
        return trimmed;
      }
    } catch (_err) {
      return "";
    }
    return "";
  }

  function applyDownloadConfig() {
    var url = sanitizeHref(cfg.downloadUrl, DEFAULT_DOWNLOAD_URL);
    var downloadBtn = document.getElementById("download-button");
    var footerReleases = document.getElementById("footer-releases");

    if (downloadBtn) {
      downloadBtn.setAttribute("href", url);
      if (url.startsWith("#") || url.startsWith("/")) {
        downloadBtn.removeAttribute("target");
        downloadBtn.removeAttribute("rel");
      }
    }
    if (footerReleases && url.startsWith("http")) {
      footerReleases.setAttribute("href", url);
    }
  }

  function initThemeToggle() {
    var root = document.documentElement;
    var toggleBtn = document.getElementById("theme-toggle");
    var labelEl = document.getElementById("theme-label");
    var mediaQuery = window.matchMedia
      ? window.matchMedia("(prefers-color-scheme: dark)")
      : null;

    function effectiveTheme() {
      var explicit = root.getAttribute("data-theme");
      if (explicit === "dark" || explicit === "light") return explicit;
      return mediaQuery && mediaQuery.matches ? "dark" : "light";
    }

    function updateLabel() {
      var current = effectiveTheme();
      if (labelEl) {
        labelEl.textContent = current === "dark" ? "Light" : "Dark";
      }
      if (toggleBtn) {
        toggleBtn.setAttribute("aria-pressed", String(current === "dark"));
      }
    }

    try {
      var stored = window.localStorage.getItem(THEME_STORAGE_KEY);
      if (stored === "dark" || stored === "light") {
        root.setAttribute("data-theme", stored);
      }
    } catch (_err) {
      /* Storage unavailable; rely on system preference. */
    }

    updateLabel();

    if (toggleBtn) {
      toggleBtn.addEventListener("click", function () {
        var next = effectiveTheme() === "dark" ? "light" : "dark";
        root.setAttribute("data-theme", next);
        try {
          window.localStorage.setItem(THEME_STORAGE_KEY, next);
        } catch (_err) {
          /* Ignore storage errors. */
        }
        updateLabel();
      });
    }

    if (mediaQuery && typeof mediaQuery.addEventListener === "function") {
      mediaQuery.addEventListener("change", updateLabel);
    }
  }

  function initSpecimenPreview() {
    var rescanBtn = document.getElementById("rescan-button");
    var indexEl = document.getElementById("specimen-index");
    var objectEl = document.getElementById("specimen-object");
    var creatureEl = document.getElementById("specimen-creature");
    var traitEl = document.getElementById("specimen-trait");
    var svgs = document.querySelectorAll(".specimen-svg[data-specimen]");
    if (!rescanBtn || svgs.length === 0) return;

    var current = 0;

    function render(idx) {
      var item = SPECIMENS[idx];
      if (!item) return;
      if (indexEl) indexEl.textContent = item.tag;
      if (objectEl) objectEl.textContent = item.object;
      if (creatureEl) creatureEl.textContent = item.creature;
      if (traitEl) traitEl.textContent = item.trait;
      svgs.forEach(function (svg) {
        var matches = Number(svg.getAttribute("data-specimen")) === idx;
        if (matches) {
          svg.removeAttribute("hidden");
        } else {
          svg.setAttribute("hidden", "");
        }
      });
    }

    rescanBtn.addEventListener("click", function () {
      current = (current + 1) % SPECIMENS.length;
      render(current);
    });
  }

  function initCopyCommand() {
    var copyBtn = document.getElementById("copy-command-button");
    var codeEl = document.getElementById("source-command");
    var statusEl = document.getElementById("copy-status");
    if (!copyBtn || !codeEl) return;

    var resetTimer = null;

    function showFeedback(text) {
      copyBtn.textContent = text;
      if (statusEl) statusEl.textContent = text;
      if (resetTimer) window.clearTimeout(resetTimer);
      resetTimer = window.setTimeout(function () {
        copyBtn.textContent = "Copy";
        if (statusEl) statusEl.textContent = "";
      }, 1800);
    }

    copyBtn.addEventListener("click", function () {
      var text = codeEl.textContent ? codeEl.textContent.trim() : "";
      if (!text) return;

      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard
          .writeText(text)
          .then(function () {
            showFeedback("Copied");
          })
          .catch(function () {
            showFeedback("Select to copy");
          });
      } else {
        showFeedback("Select to copy");
      }
    });
  }

  function formatRelativeTime(isoString) {
    if (!isoString) return "";
    var ts = Date.parse(isoString);
    if (Number.isNaN(ts)) return "";
    var diffSec = Math.max(0, Math.floor((Date.now() - ts) / 1000));
    if (diffSec < 60) return "just now";
    if (diffSec < 3600) return Math.floor(diffSec / 60) + "m ago";
    if (diffSec < 86400) return Math.floor(diffSec / 3600) + "h ago";
    var days = Math.floor(diffSec / 86400);
    if (days < 30) return days + "d ago";
    return new Date(ts).toISOString().slice(0, 10);
  }

  function clearNode(node) {
    while (node.firstChild) {
      node.removeChild(node.firstChild);
    }
  }

  function initLiveRegistry() {
    var baseUrl = normalizeSupabaseBase(cfg.supabaseUrl);
    var anonKey =
      typeof cfg.supabaseAnonKey === "string" ? cfg.supabaseAnonKey.trim() : "";

    var section = document.getElementById("live-section");
    if (!section || !baseUrl || !anonKey) return;

    var tabHatches = document.getElementById("tab-hatches");
    var tabSpecies = document.getElementById("tab-species");
    var panelHatches = document.getElementById("panel-hatches");
    var panelSpecies = document.getElementById("panel-species");
    var refreshBtn = document.getElementById("live-refresh");
    var rarityBar = document.getElementById("rarity-filters");
    var hatchesMeta = document.getElementById("hatches-meta");
    var hatchesList = document.getElementById("hatches-list");
    var speciesSearch = document.getElementById("species-search");
    var speciesMeta = document.getElementById("species-meta");
    var speciesList = document.getElementById("species-list");

    var state = {
      activeTab: "hatches",
      rarity: "",
      speciesQuery: "",
      speciesLoaded: false,
    };

    var headers = {
      apikey: anonKey,
      Authorization: "Bearer " + anonKey,
      Accept: "application/json",
    };

    function fetchJson(path, params) {
      var url = new URL(baseUrl + "/functions/v1/" + path);
      Object.keys(params || {}).forEach(function (key) {
        var val = params[key];
        if (val !== undefined && val !== null && String(val).trim() !== "") {
          url.searchParams.set(key, String(val));
        }
      });
      return fetch(url.toString(), { method: "GET", headers: headers }).then(
        function (res) {
          if (!res.ok) {
            throw new Error("Request failed (" + res.status + ")");
          }
          return res.json();
        },
      );
    }

    function renderHatches(payload) {
      clearNode(hatchesList);
      var rows = Array.isArray(payload.hatches) ? payload.hatches : [];
      var firstCount = Number(payload.first_discoveries) || 0;

      if (rows.length === 0) {
        hatchesMeta.textContent = "No hatches recorded yet.";
        return;
      }

      hatchesMeta.textContent =
        rows.length +
        " recent " +
        (rows.length === 1 ? "hatch" : "hatches") +
        (firstCount > 0 ? " / " + firstCount + " first discovery" : "");

      rows.forEach(function (item) {
        var li = document.createElement("li");
        li.className = "registry-row";

        var primary = document.createElement("div");
        primary.className = "row-primary";

        var title = document.createElement("span");
        title.className = "row-title";
        title.textContent = item.creature_name || "Unnamed";

        var sub = document.createElement("span");
        sub.className = "row-sub";
        sub.textContent = item.object_label || item.species_id || "";

        primary.appendChild(title);
        if (sub.textContent) primary.appendChild(sub);

        var detail = document.createElement("div");
        detail.className = "row-detail";
        detail.textContent = item.finder_name ? "by " + item.finder_name : "";

        var end = document.createElement("div");
        end.className = "row-end";

        if (item.first_discovery) {
          var firstBadge = document.createElement("span");
          firstBadge.className = "badge badge-first";
          firstBadge.textContent = "First";
          end.appendChild(firstBadge);
        }

        if (item.rarity) {
          var rarityBadge = document.createElement("span");
          rarityBadge.className = "badge";
          rarityBadge.textContent = String(item.rarity);
          end.appendChild(rarityBadge);
        }

        var timeEl = document.createElement("span");
        timeEl.textContent = formatRelativeTime(item.hatched_at);
        if (timeEl.textContent) end.appendChild(timeEl);

        li.appendChild(primary);
        li.appendChild(detail);
        li.appendChild(end);
        hatchesList.appendChild(li);
      });
    }

    function renderSpecies(payload) {
      clearNode(speciesList);
      var rows = Array.isArray(payload.species) ? payload.species : [];

      if (rows.length === 0) {
        speciesMeta.textContent = state.speciesQuery
          ? 'No species matching "' + state.speciesQuery + '".'
          : "No species indexed yet.";
        return;
      }

      speciesMeta.textContent =
        rows.length + " " + (rows.length === 1 ? "species" : "species shown");

      rows.forEach(function (item) {
        var li = document.createElement("li");
        li.className = "registry-row";

        var primary = document.createElement("div");
        primary.className = "row-primary";

        var title = document.createElement("span");
        title.className = "row-title";
        title.textContent = item.display_name || item.species_id || "Unknown";

        var sub = document.createElement("span");
        sub.className = "row-sub";
        sub.textContent = item.object_archetype_key || "";

        primary.appendChild(title);
        if (sub.textContent) primary.appendChild(sub);

        var detailParts = [
          item.taxonomic_order,
          item.dominant_material,
          item.chassis_form,
        ].filter(Boolean);
        var detail = document.createElement("div");
        detail.className = "row-detail";
        detail.textContent = detailParts.join(" / ");

        var end = document.createElement("div");
        end.className = "row-end";

        if (item.is_canonical) {
          var canonBadge = document.createElement("span");
          canonBadge.className = "badge";
          canonBadge.textContent = "Canonical";
          end.appendChild(canonBadge);
        }

        var countEl = document.createElement("span");
        var count = Number(item.discovery_count) || 0;
        countEl.textContent = count + (count === 1 ? " scan" : " scans");
        end.appendChild(countEl);

        li.appendChild(primary);
        li.appendChild(detail);
        li.appendChild(end);
        speciesList.appendChild(li);
      });
    }

    function loadHatches() {
      hatchesMeta.textContent = "Loading hatches...";
      return fetchJson("hatch-wall-feed", {
        limit: 15,
        rarity: state.rarity,
      })
        .then(function (data) {
          section.hidden = false;
          renderHatches(data);
        })
        .catch(function () {
          if (!section.hidden) {
            hatchesMeta.textContent = "Unable to reach hatch wall feed.";
          }
        });
    }

    function loadSpecies() {
      speciesMeta.textContent = "Loading species...";
      return fetchJson("species-lookup", {
        limit: 20,
        q: state.speciesQuery,
      })
        .then(function (data) {
          state.speciesLoaded = true;
          section.hidden = false;
          renderSpecies(data);
        })
        .catch(function () {
          if (!section.hidden) {
            speciesMeta.textContent = "Unable to reach species lookup.";
          }
        });
    }

    function switchTab(nextTab) {
      state.activeTab = nextTab;
      var showHatches = nextTab === "hatches";

      tabHatches.setAttribute("aria-selected", String(showHatches));
      tabSpecies.setAttribute("aria-selected", String(!showHatches));
      panelHatches.hidden = !showHatches;
      panelSpecies.hidden = showHatches;

      if (!showHatches && !state.speciesLoaded) {
        loadSpecies();
      }
    }

    tabHatches.addEventListener("click", function () {
      switchTab("hatches");
    });

    tabSpecies.addEventListener("click", function () {
      switchTab("species");
    });

    if (refreshBtn) {
      refreshBtn.addEventListener("click", function () {
        if (state.activeTab === "hatches") {
          loadHatches();
        } else {
          loadSpecies();
        }
      });
    }

    if (rarityBar) {
      rarityBar.addEventListener("click", function (event) {
        var btn = event.target.closest("button[data-rarity]");
        if (!btn) return;
        state.rarity = btn.getAttribute("data-rarity") || "";
        var pills = rarityBar.querySelectorAll("button[data-rarity]");
        pills.forEach(function (pill) {
          pill.classList.toggle("is-active", pill === btn);
        });
        loadHatches();
      });
    }

    if (speciesSearch) {
      var searchTimer = null;
      speciesSearch.addEventListener("input", function () {
        state.speciesQuery = speciesSearch.value.trim();
        if (searchTimer) window.clearTimeout(searchTimer);
        searchTimer = window.setTimeout(loadSpecies, 260);
      });
    }

    loadHatches();
  }

  applyDownloadConfig();
  initThemeToggle();
  initSpecimenPreview();
  initCopyCommand();
  initLiveRegistry();
})();
