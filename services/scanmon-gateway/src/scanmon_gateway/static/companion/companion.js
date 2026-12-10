    (function () {
      "use strict";

      const ROOT = document.getElementById("scanmon-app");
      const DEFAULT_ROOM = ROOT.dataset.defaultRoom || "NYC1";
      const LAN_AUTH_REQUIRED = ROOT.dataset.lanAuthRequired === "true";
      const ROOM_FALLBACK = ROOT.dataset.roomFallback === "true";
      const MAX_PLAYERS = parseInt(ROOT.dataset.maxPlayers || "16", 10) || 16;

      const PLAZA_BOUNDS = { minX: -28.0, maxX: 38.0, minZ: -38.0, maxZ: 26.0 };
      const MAX_UPLOAD_SAFE_BYTES = 220 * 1024;
      const STATE_INTERVAL_MS = 50;
      const MOVE_SPEED_MPS = 6.2;
      const ROOM_RE = /^[A-Z0-9]{4}$/;
      const HEX_RE = /^#[0-9A-Fa-f]{6}$/;

      // Screens
      const screens = {
        intro: document.getElementById("screen-intro"),
        camera: document.getElementById("screen-camera"),
        reveal: document.getElementById("screen-reveal"),
        play: document.getElementById("screen-play"),
      };

      // DOM refs
      const worldCanvas = document.getElementById("world-canvas");
      const worldCtx = worldCanvas.getContext("2d");
      const liveVideo = document.getElementById("live-video");
      const camFallbackStage = document.getElementById("cam-fallback-stage");
      const magicSweep = document.getElementById("magic-sweep");
      const cameraInput = document.getElementById("camera-input");
      const previewCanvas = document.getElementById("preview-canvas");
      const previewCtx = previewCanvas.getContext("2d");
      const camControlsEl = document.querySelector(".cam-controls");
      const segStageEl = document.getElementById("seg-stage");
      const segCanvas = document.getElementById("seg-canvas");
      const segCtx = segCanvas.getContext("2d");
      const segConfirmDock = document.getElementById("seg-confirm-dock");
      const segHintEl = document.getElementById("seg-hint");
      const btnSegRetake = document.getElementById("btn-seg-retake");
      const btnSegConfirm = document.getElementById("btn-seg-confirm");
      const atlasCanvas = document.getElementById("atlas-canvas");
      const atlasCtx = atlasCanvas.getContext("2d");
      const thinkingDock = document.getElementById("thinking-dock");
      const thinkingShimmerText = document.getElementById("thinking-shimmer-text");
      const thinkingSubText = document.getElementById("thinking-sub-text");

      const introRoomLbl = document.getElementById("intro-room-lbl");
      const camRoomLbl = document.getElementById("cam-room-lbl");
      const btnOpenCamera = document.getElementById("btn-open-camera");
      const btnIntroDemo = document.getElementById("btn-intro-demo");
      const btnCamBack = document.getElementById("btn-cam-back");
      const btnSnapCamera = document.getElementById("btn-snap-camera");
      const btnDemoHatch = document.getElementById("btn-demo-hatch");
      const btnBackToController = document.getElementById("btn-back-to-controller");
      const camPartnerInitials = document.getElementById("cam-partner-initials");

      const holoCard = document.getElementById("holo-card");
      const holoSheen = document.getElementById("holo-sheen");
      const specimenArtCanvas = document.getElementById("specimen-art-canvas");
      const specimenArtCtx = specimenArtCanvas.getContext("2d");
      const discoveryBadgeEl = document.getElementById("discovery-badge");
      const specimenNameEl = document.getElementById("specimen-name");
      const specimenMetaEl = document.getElementById("specimen-meta");
      const specimenTaglineEl = document.getElementById("specimen-tagline");
      const specimenTraitsEl = document.getElementById("specimen-traits");
      const swatchStripEl = document.getElementById("swatch-strip");
      const btnEnterWorld = document.getElementById("btn-enter-world");
      const btnRevealAgain = document.getElementById("btn-reveal-again");

      const playAvatarBadge = document.getElementById("play-avatar-badge");
      const controllerCreatureSub = document.getElementById("controller-creature-sub");
      const btnRescan = document.getElementById("btn-rescan");
      const wsConnDot = document.getElementById("ws-conn-dot");
      const peerCounterPill = document.getElementById("peer-counter-pill");
      const pingPill = document.getElementById("ping-pill");
      const thumbStage = document.getElementById("thumbstick-stage");
      const thumbKnob = document.getElementById("thumbstick-knob");
      const abilityPadGrid = document.getElementById("ability-pad-grid");
      const emoteTray = document.getElementById("emote-tray");
      const btnEmoteToggle = document.getElementById("btn-emote-toggle");

      const coopBossBanner = document.getElementById("coop-boss-banner");
      const bossLiveDot = document.getElementById("boss-live-dot");
      const bossNameLabel = document.getElementById("boss-name-label");
      const bossMaterialBadge = document.getElementById("boss-material-badge");
      const bossChainBadge = document.getElementById("boss-chain-badge");
      const bossStaggerBadge = document.getElementById("boss-stagger-badge");
      const bossBarsWrap = document.getElementById("boss-bars-wrap");
      const bossHpReadout = document.getElementById("boss-hp-readout");
      const bossHpFill = document.getElementById("boss-hp-fill");
      const bossPoiseFill = document.getElementById("boss-poise-fill");
      const bossWeakpointsWrap = document.getElementById("boss-weakpoints-wrap");
      const bossWeakpointsGrid = document.getElementById("boss-weakpoints-grid");
      const bossShatterStrip = document.getElementById("boss-shatter-strip");
      const bossContributorsRow = document.getElementById("boss-contributors-row");
      const bossMilestoneBox = document.getElementById("boss-milestone-box");
      const bossMilestoneGoal = document.getElementById("boss-milestone-goal");
      const bossMilestoneFill = document.getElementById("boss-milestone-fill");
      const bossMilestoneChips = document.getElementById("boss-milestone-chips");
      const bossVictoryStrip = document.getElementById("boss-victory-strip");
      const btnSummonRaid = document.getElementById("btn-summon-raid");
      const btnQuickDuel = document.getElementById("btn-quick-duel");
      const btnCoopStrike = document.getElementById("btn-coop-strike");
      const pvpChallengeBanner = document.getElementById("pvp-challenge-banner");
      const pvpChallengeText = document.getElementById("pvp-challenge-text");
      const btnPvpAccept = document.getElementById("btn-pvp-accept");
      const btnPvpDecline = document.getElementById("btn-pvp-decline");
      const pvpMatchHud = document.getElementById("pvp-match-hud");
      const pvpMatchRoleLbl = document.getElementById("pvp-match-role-lbl");
      const pvpMatchStatusLbl = document.getElementById("pvp-match-status-lbl");
      const pvpAName = document.getElementById("pvp-a-name");
      const pvpASpecies = document.getElementById("pvp-a-species");
      const pvpAHpFill = document.getElementById("pvp-a-hp-fill");
      const pvpAPoiseFill = document.getElementById("pvp-a-poise-fill");
      const pvpAHpNum = document.getElementById("pvp-a-hp-num");
      const pvpBName = document.getElementById("pvp-b-name");
      const pvpBSpecies = document.getElementById("pvp-b-species");
      const pvpBHpFill = document.getElementById("pvp-b-hp-fill");
      const pvpBPoiseFill = document.getElementById("pvp-b-poise-fill");
      const pvpBHpNum = document.getElementById("pvp-b-hp-num");
      const pvpEventStrip = document.getElementById("pvp-event-strip");
      const btnPvpForfeit = document.getElementById("btn-pvp-forfeit");
      const pvpResultStrip = document.getElementById("pvp-result-strip");
      const pvpLeaderboardBlock = document.getElementById("pvp-leaderboard-block");
      const pvpLeaderboardList = document.getElementById("pvp-leaderboard-list");

      const roomSheetBg = document.getElementById("room-sheet-bg");
      const sheetTitle = document.getElementById("sheet-title");
      const btnSheetClose = document.getElementById("btn-sheet-close");
      const btnSheetSave = document.getElementById("btn-sheet-save");
      const playerNameInput = document.getElementById("player-name-input");
      const roomCodeInput = document.getElementById("room-code-input");
      const lanTokenWrap = document.getElementById("lan-token-wrap");
      const lanTokenInput = document.getElementById("lan-token-input");
      const rosterListEl = document.getElementById("roster-list");
      const toastBar = document.getElementById("toast-bar");

      // State
      let scaleCmHint = 18;
      let demoCycleIndex = 0;
      let lastCaptureWasRealPhoto = false;
      let activeScreen = "intro";
      let activePvpMatch = null;
      let incomingPvpChallenge = null;
      let pvpLeaderboard = [];
      let pvpResultTimer = null;

      // Segmentation Confirm & ChatGPT Atlas Perimeter Halo State
      const rawCaptureCanvas = document.createElement("canvas");
      rawCaptureCanvas.width = 784;
      rawCaptureCanvas.height = 784;
      const rawCaptureCtx = rawCaptureCanvas.getContext("2d");
      const segLayerCanvas = document.createElement("canvas");
      const segLayerCtx = segLayerCanvas.getContext("2d");
      let segReviewOpen = false;
      let segThinkingActive = false;
      let segSeedNorm = { x: 0.5, y: 0.5 };
      let segMaskData = null;
      let segPendingFilename = "scanmon_capture.webp";
      let thinkingStepTimer = null;
      let atlasMode = "off"; // "off" | "lock" | "thinking"

      // Embedded real Metal 4.0 Washington Square backdrop & 3D studio portraits (zero external URLs)
      const WORLD_BG_IMG = new Image();
      let worldBgReady = false;
      WORLD_BG_IMG.onload = () => { worldBgReady = true; };
      WORLD_BG_IMG.src = "__ART_WASHSQ__";

      const PORTRAIT_IMGS = {};
      for (const [key, uri] of [
        ["kilnmug", "__ART_KILNMUG__"],
        ["voltcoil", "__ART_VOLTCOIL__"],
        ["shutterhop", "__ART_SHUTTERHOP__"],
      ]) {
        const im = new Image();
        im.src = uri;
        PORTRAIT_IMGS[key] = im;
      }
      let mediaStream = null;
      let currentScanResult = null;
      let currentBlueprint = null;
      let currentSwatches = ["#D9744A", "#EFE6DA", "#704330", "#E8B088"];
      let currentBoss = null;
      let selectedWeakpointId = null;
      let shatterTimer = null;
      let toastTimer = null;
      let activeRoomCode = DEFAULT_ROOM;
      let activeDistrict = "manhattan_pilot";
      let ws = null;
      let wsConnected = false;
      let reconnectTimer = null;
      let pingTimer = null;
      let loopTimer = null;
      let lastFrameMs = 0;
      let lastStateSentMs = 0;
      let wasMoving = false;
      let roomPlayerCount = 1;
      const peersMap = new Map();
      const bursts = [];

      function getOrCreatePlayerId() {
        try {
          const existing = sessionStorage.getItem("scanmon_player_id");
          if (existing && /^ply_web_[a-z0-9]{8}$/.test(existing)) return existing;
        } catch (_) {}
        const bytes = new Uint8Array(4);
        crypto.getRandomValues(bytes);
        const hex = Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
        const created = "ply_web_" + hex;
        try { sessionStorage.setItem("scanmon_player_id", created); } catch (_) {}
        return created;
      }

      const playerId = getOrCreatePlayerId();
      const spawnAngle = (parseInt(playerId.slice(-4), 16) % 360) * (Math.PI / 180);
      const pos = {
        x: Math.round((8.5 + Math.cos(spawnAngle) * 3.0) * 100) / 100,
        y: 0.05,
        z: Math.round((-9.0 + Math.sin(spawnAngle) * 3.0) * 100) / 100,
      };
      let yaw = 0.0;
      const inputVec = { x: 0, z: 0 };
      const keyState = { up: false, down: false, left: false, right: false };
      let activePointerId = null;
      let clickTarget = null;

      function clearChildren(el) {
        while (el.firstChild) el.removeChild(el.firstChild);
      }

      function showToast(msg, isErr) {
        toastBar.textContent = msg;
        toastBar.className = "toast show" + (isErr ? " err" : "");
        if (toastTimer) clearTimeout(toastTimer);
        toastTimer = setTimeout(() => {
          toastBar.classList.remove("show");
        }, isErr ? 3600 : 2100);
      }

      function getCleanRoomCode() {
        const raw = (roomCodeInput.value || "").trim().toUpperCase();
        return ROOM_RE.test(raw) ? raw : DEFAULT_ROOM;
      }

      function getCleanPlayerName() {
        const raw = (playerNameInput.value || "").trim().slice(0, 24);
        return raw || ("SCOUT-" + playerId.slice(-4).toUpperCase());
      }

      function getLanToken() {
        return (lanTokenInput.value || "").trim();
      }

      function syncRoomLabels() {
        const code = getCleanRoomCode();
        introRoomLbl.textContent = roomPlayerCount > 1 ? (code + " · " + roomPlayerCount) : code;
        camRoomLbl.textContent = code;
        peerCounterPill.textContent = code + " · " + roomPlayerCount;
      }

      function openRoomSheet(requirePasscode) {
        sheetTitle.textContent = requirePasscode ? "Enter Host Passcode" : "Room & Scout";
        const showPass = Boolean(requirePasscode || (LAN_AUTH_REQUIRED && !getLanToken()));
        lanTokenWrap.classList.toggle("hidden", !showPass);
        roomSheetBg.classList.remove("hidden");
      }

      function closeRoomSheet() {
        roomSheetBg.classList.add("hidden");
      }

      function extractAndStripHashToken() {
        const rawHash = window.location.hash || "";
        if (!rawHash || rawHash.length < 2) return;
        const params = new URLSearchParams(rawHash.slice(1));
        const hashToken = (params.get("token") || "").trim();
        const hashRoom = (params.get("room") || "").trim().toUpperCase();
        if (hashToken) {
          lanTokenInput.value = hashToken;
        }
        if (ROOM_RE.test(hashRoom)) {
          roomCodeInput.value = hashRoom;
          activeRoomCode = hashRoom;
        }
        try {
          window.history.replaceState(null, "", window.location.pathname + window.location.search);
        } catch (_) {}
      }

      function stopCameraStream() {
        if (mediaStream) {
          try {
            for (const tr of mediaStream.getTracks()) tr.stop();
          } catch (_) {}
          mediaStream = null;
        }
        liveVideo.srcObject = null;
        liveVideo.classList.add("hidden");
        camFallbackStage.classList.remove("hidden");
      }

      async function tryStartLiveCamera() {
        if (mediaStream) return;
        if (!navigator.mediaDevices || typeof navigator.mediaDevices.getUserMedia !== "function") {
          return;
        }
        try {
          const stream = await navigator.mediaDevices.getUserMedia({
            video: { facingMode: { ideal: "environment" } },
            audio: false,
          });
          if (activeScreen !== "camera") {
            for (const tr of stream.getTracks()) tr.stop();
            return;
          }
          mediaStream = stream;
          liveVideo.srcObject = stream;
          liveVideo.classList.remove("hidden");
          camFallbackStage.classList.add("hidden");
        } catch (_) {
          // Graceful fallback to native camera file picker on HTTP LAN or denied permission
        }
      }

      function showScreen(name) {
        activeScreen = name;
        for (const k of Object.keys(screens)) {
          screens[k].classList.toggle("active", k === name);
        }
        if (name === "camera") {
          if (!segReviewOpen && !segThinkingActive) {
            tryStartLiveCamera();
          }
        } else {
          closeSegReview(false);
          stopCameraStream();
        }
      }

      // =====================================================================
      // Interactive Client-Side Object Segmentation (Sobel Boundary + Active Polar Contour)
      // Finds smooth, organic object silhouette hugging sharp foreground edges (zero jagged bleed!).
      // =====================================================================
      function computeForegroundSegmentation(srcCanvas, seedNx, seedNy) {
        const GW = 196;
        const GH = 196;
        const work = document.createElement("canvas");
        work.width = GW;
        work.height = GH;
        const wctx = work.getContext("2d", { willReadFrequently: true });
        wctx.drawImage(srcCanvas, 0, 0, GW, GH);
        const data = wctx.getImageData(0, 0, GW, GH).data;

        const sx = Math.max(16, Math.min(GW - 17, Math.round(seedNx * GW)));
        const sy = Math.max(16, Math.min(GH - 17, Math.round(seedNy * GH)));

        // 1. Grayscale & Sobel gradient magnitude map (detects real physical object edges vs smooth bokeh/table)
        const lum = new Float32Array(GW * GH);
        for (let i = 0; i < GW * GH; i += 1) {
          const idx = i * 4;
          lum[i] = 0.299 * data[idx] + 0.587 * data[idx + 1] + 0.114 * data[idx + 2];
        }
        const grad = new Float32Array(GW * GH);
        for (let y = 1; y < GH - 1; y += 1) {
          for (let x = 1; x < GW - 1; x += 1) {
            const p = y * GW + x;
            const gx = -lum[p - GW - 1] + lum[p - GW + 1] - 2 * lum[p - 1] + 2 * lum[p + 1] - lum[p + GW - 1] + lum[p + GW + 1];
            const gy = -lum[p - GW - 1] - 2 * lum[p - GW] - lum[p - GW + 1] + lum[p + GW - 1] + 2 * lum[p + GW] + lum[p + GW + 1];
            grad[p] = Math.hypot(gx, gy) * 0.25;
          }
        }

        // 2. Sample perimeter background mean RGB (corners + outer margin)
        let bgr = 0; let bgg = 0; let bgb = 0; let bgc = 0;
        for (let i = 0; i < GW; i += 4) {
          for (const row of [3, GH - 4]) {
            const idx = (row * GW + i) * 4;
            bgr += data[idx]; bgg += data[idx + 1]; bgb += data[idx + 2]; bgc += 1;
          }
        }
        for (let j = 0; j < GH; j += 4) {
          for (const col of [3, GW - 4]) {
            const idx = (j * GW + col) * 4;
            bgr += data[idx]; bgg += data[idx + 1]; bgb += data[idx + 2]; bgc += 1;
          }
        }
        bgr /= Math.max(1, bgc); bgg /= Math.max(1, bgc); bgb /= Math.max(1, bgc);

        // 3. Cast 64 polar rays outward from subject seed to locate the true outer physical boundary!
        //    Combines Sobel edge gradient energy + foreground-vs-background saliency drop across the rim
        const RAYS = 64;
        const radii = new Float32Array(RAYS);
        const minR = GW * 0.11;
        const maxR = GW * 0.35;

        for (let k = 0; k < RAYS; k += 1) {
          const ang = (k / RAYS) * Math.PI * 2;
          const ca = Math.cos(ang);
          const sa = Math.sin(ang);
          let bestR = GW * 0.22;
          let bestScore = -1e9;

          for (let r = minR; r <= maxR; r += 1.5) {
            const px = Math.round(sx + ca * r);
            const py = Math.round(sy + sa * r);
            if (px <= 6 || px >= GW - 7 || py <= 6 || py >= GH - 7) break;
            const p = py * GW + px;
            // Inside sample (just inside candidate boundary) vs outside sample (expected background!)
            const ox = Math.max(1, Math.min(GW - 2, Math.round(sx + ca * (r + 7))));
            const oy = Math.max(1, Math.min(GH - 2, Math.round(sy + sa * (r + 7))));
            const oIdx = (oy * GW + ox) * 4;
            const ix = Math.max(1, Math.min(GW - 2, Math.round(sx + ca * Math.max(2, r - 6))));
            const iy = Math.max(1, Math.min(GH - 2, Math.round(sy + sa * Math.max(2, r - 6))));
            const iIdx = (iy * GW + ix) * 4;

            const edgeE = grad[p];
            const inBgDist = Math.hypot(data[iIdx] - bgr, data[iIdx + 1] - bgg, data[iIdx + 2] - bgb);
            const outBgDist = Math.hypot(data[oIdx] - bgr, data[oIdx + 1] - bgg, data[oIdx + 2] - bgb);
            // Positive when inside is distinct from background and outside settles into background!
            const fgDrop = Math.max(-24, Math.min(85, inBgDist - outBgDist));
            const inOutContrast = Math.hypot(data[iIdx] - data[oIdx], data[iIdx + 1] - data[oIdx + 1], data[iIdx + 2] - data[oIdx + 2]);
            const rNorm = (r - minR) / (maxR - minR);
            const prior = Math.exp(-Math.pow((rNorm - 0.46) / 0.36, 2)) * 22.0;
            const score = edgeE * 1.45 + fgDrop * 0.72 + inOutContrast * 0.42 + prior;
            if (score > bestScore) {
              bestScore = score;
              bestR = r;
            }
          }
          radii[k] = bestR;
        }

        // 4. Radial cohesion + circular median + 4-pass Gaussian smoothing -> silky organic object silhouette!
        const sortedAll = Array.from(radii).sort((a, b) => a - b);
        const globalMed = sortedAll[Math.floor(RAYS * 0.5)];
        const minClamp = Math.max(minR, globalMed * 0.74);
        const maxClamp = Math.min(maxR, globalMed * 1.28);
        for (let k = 0; k < RAYS; k += 1) {
          radii[k] = Math.max(minClamp, Math.min(maxClamp, radii[k]));
        }
        const medR = new Float32Array(RAYS);
        for (let k = 0; k < RAYS; k += 1) {
          const vals = [
            radii[(k - 2 + RAYS) % RAYS],
            radii[(k - 1 + RAYS) % RAYS],
            radii[k],
            radii[(k + 1) % RAYS],
            radii[(k + 2) % RAYS],
          ].sort((a, b) => a - b);
          medR[k] = vals[2];
        }
        let smR = medR;
        for (let pass = 0; pass < 4; pass += 1) {
          const nxt = new Float32Array(RAYS);
          for (let k = 0; k < RAYS; k += 1) {
            nxt[k] = 0.25 * smR[(k - 1 + RAYS) % RAYS] + 0.50 * smR[k] + 0.25 * smR[(k + 1) % RAYS];
          }
          smR = nxt;
        }

        // 5. Build crisp smooth polygon points (normalized 0..1) + feathered mask canvas
        const contourPts = [];
        let polyArea = 0;
        for (let k = 0; k < RAYS; k += 1) {
          const ang = (k / RAYS) * Math.PI * 2;
          const x = Math.max(3, Math.min(GW - 4, sx + Math.cos(ang) * smR[k]));
          const y = Math.max(3, Math.min(GH - 4, sy + Math.sin(ang) * smR[k]));
          contourPts.push([x / GW, y / GH]);
        }
        for (let k = 0; k < RAYS; k += 1) {
          const p0 = contourPts[k];
          const p1 = contourPts[(k + 1) % RAYS];
          polyArea += (p0[0] * p1[1] - p1[0] * p0[1]) * 0.5;
        }
        const coveragePct = Math.max(8, Math.min(72, Math.round(Math.abs(polyArea) * 100)));

        const maskCanvas = document.createElement("canvas");
        maskCanvas.width = GW;
        maskCanvas.height = GH;
        const mctx = maskCanvas.getContext("2d");
        mctx.fillStyle = "#FFFFFF";
        mctx.beginPath();
        for (let k = 0; k < RAYS; k += 1) {
          const pt = contourPts[k];
          const nx = contourPts[(k + 1) % RAYS];
          const mx = ((pt[0] + nx[0]) * 0.5) * GW;
          const my = ((pt[1] + nx[1]) * 0.5) * GH;
          if (k === 0) mctx.moveTo(mx, my);
          else mctx.quadraticCurveTo(pt[0] * GW, pt[1] * GH, mx, my);
        }
        mctx.closePath();
        mctx.fill();

        return {
          width: GW,
          height: GH,
          maskCanvas,
          contourPts,
          coveragePct,
        };
      }

      function applySegmentationMaskToNeutralMatte() {
        previewCtx.fillStyle = "#808080";
        previewCtx.fillRect(0, 0, 784, 784);
        if (!segMaskData || !segMaskData.maskCanvas) {
          previewCtx.drawImage(rawCaptureCanvas, 0, 0, 784, 784);
          return;
        }
        const fg = document.createElement("canvas");
        fg.width = 784;
        fg.height = 784;
        const fctx = fg.getContext("2d");
        fctx.drawImage(rawCaptureCanvas, 0, 0, 784, 784);
        fctx.globalCompositeOperation = "destination-in";
        fctx.imageSmoothingEnabled = true;
        fctx.drawImage(segMaskData.maskCanvas, 0, 0, 784, 784);
        previewCtx.drawImage(fg, 0, 0);
      }

      function openSegReview(filename) {
        segPendingFilename = filename || "scanmon_capture.webp";
        segSeedNorm = { x: 0.5, y: 0.5 };
        segMaskData = computeForegroundSegmentation(rawCaptureCanvas, segSeedNorm.x, segSeedNorm.y);
        segReviewOpen = true;
        segThinkingActive = false;
        atlasMode = "lock";
        segStageEl.classList.add("open");
        segConfirmDock.classList.add("open");
        thinkingDock.classList.remove("open");
        atlasCanvas.classList.add("active");
        if (camControlsEl) camControlsEl.classList.add("hidden");
        stopCameraStream();
        segHintEl.textContent = "Subject isolated · Tap photo to adjust";
        resizeOverlayCanvases();
      }

      function closeSegReview(restartCam) {
        segReviewOpen = false;
        segThinkingActive = false;
        atlasMode = "off";
        if (thinkingStepTimer) {
          clearInterval(thinkingStepTimer);
          thinkingStepTimer = null;
        }
        segStageEl.classList.remove("open");
        segConfirmDock.classList.remove("open");
        thinkingDock.classList.remove("open");
        atlasCanvas.classList.remove("active");
        if (camControlsEl) camControlsEl.classList.remove("hidden");
        if (restartCam && activeScreen === "camera") {
          tryStartLiveCamera();
        }
      }

      function setThinkingState(isThinking) {
        segThinkingActive = isThinking;
        if (thinkingStepTimer) {
          clearInterval(thinkingStepTimer);
          thinkingStepTimer = null;
        }
        if (isThinking) {
          atlasMode = "thinking";
          atlasCanvas.classList.add("active");
          segConfirmDock.classList.remove("open");
          thinkingDock.classList.add("open");
          const phases = [
            ["Tracing object silhouette…", "Isolating subject on-device"],
            ["Reading material & pigment…", "Sampling texture & sheen"],
            ["Awakening your Scanmon…", "Syncing to Washington Square"],
          ];
          let idx = 0;
          thinkingShimmerText.textContent = phases[0][0];
          thinkingSubText.textContent = phases[0][1];
          thinkingStepTimer = setInterval(() => {
            idx = (idx + 1) % phases.length;
            thinkingShimmerText.textContent = phases[idx][0];
            thinkingSubText.textContent = phases[idx][1];
          }, 1150);
        } else {
          thinkingDock.classList.remove("open");
          if (!segReviewOpen) {
            atlasMode = "off";
            atlasCanvas.classList.remove("active");
          }
        }
      }

      function renderSegmentationPreview(t) {
        if (!segReviewOpen && !segThinkingActive) return;
        const w = window.innerWidth;
        const h = window.innerHeight;
        segCtx.clearRect(0, 0, w, h);

        const sc = Math.max(w / 784, h / 784);
        const dw = 784 * sc;
        const dh = 784 * sc;
        const dx = (w - dw) * 0.5;
        const dy = (h - dh) * 0.5;

        segCtx.drawImage(rawCaptureCanvas, dx, dy, dw, dh);
        segCtx.fillStyle = segThinkingActive ? "rgba(7, 8, 12, 0.66)" : "rgba(7, 8, 12, 0.52)";
        segCtx.fillRect(0, 0, w, h);

        if (!segMaskData || !segMaskData.maskCanvas) return;

        if (segLayerCanvas.width !== Math.max(1, Math.round(w)) || segLayerCanvas.height !== Math.max(1, Math.round(h))) {
          segLayerCanvas.width = Math.max(1, Math.round(w));
          segLayerCanvas.height = Math.max(1, Math.round(h));
        }
        segLayerCtx.globalCompositeOperation = "source-over";
        segLayerCtx.clearRect(0, 0, segLayerCanvas.width, segLayerCanvas.height);
        segLayerCtx.drawImage(rawCaptureCanvas, dx, dy, dw, dh);

        const sweep = ((t * 0.00055) % 1.6) - 0.3;
        const wash = segLayerCtx.createLinearGradient(dx + dw * (sweep - 0.25), dy, dx + dw * (sweep + 0.25), dy + dh);
        wash.addColorStop(0, "rgba(182, 132, 255, 0.16)");
        wash.addColorStop(0.5, segThinkingActive ? "rgba(255, 224, 198, 0.44)" : "rgba(220, 186, 255, 0.34)");
        wash.addColorStop(1, "rgba(255, 114, 72, 0.18)");
        segLayerCtx.fillStyle = wash;
        segLayerCtx.fillRect(0, 0, segLayerCanvas.width, segLayerCanvas.height);

        segLayerCtx.globalCompositeOperation = "destination-in";
        segLayerCtx.imageSmoothingEnabled = true;
        segLayerCtx.drawImage(segMaskData.maskCanvas, dx, dy, dw, dh);
        segCtx.drawImage(segLayerCanvas, 0, 0, w, h);

        // 3. Silky smooth Bezier SAM / Apple Visual Look Up Glowing Object Contour!
        const pts = segMaskData.contourPts;
        if (pts && pts.length > 2) {
          const pulse = 0.78 + 0.22 * Math.sin(t * 0.004);
          segCtx.save();
          segCtx.beginPath();
          const n = pts.length;
          for (let i = 0; i < n; i += 1) {
            const p0 = pts[i];
            const p1 = pts[(i + 1) % n];
            const mx = dx + ((p0[0] + p1[0]) * 0.5) * dw;
            const my = dy + ((p0[1] + p1[1]) * 0.5) * dh;
            if (i === 0) segCtx.moveTo(mx, my);
            else segCtx.quadraticCurveTo(dx + p0[0] * dw, dy + p0[1] * dh, mx, my);
          }
          segCtx.closePath();

          // Soft iridescent violet outer aura
          segCtx.shadowColor = "rgba(214, 160, 255, " + (0.88 * pulse).toFixed(2) + ")";
          segCtx.shadowBlur = 16;
          segCtx.strokeStyle = "rgba(226, 186, 255, " + (0.72 * pulse).toFixed(2) + ")";
          segCtx.lineWidth = 4.2;
          segCtx.stroke();

          // Razor-sharp pearlescent white inner contour line
          segCtx.shadowBlur = 4;
          segCtx.strokeStyle = "rgba(255, 253, 250, " + (0.96 * pulse).toFixed(2) + ")";
          segCtx.lineWidth = 1.8;
          segCtx.stroke();
          segCtx.restore();
        }

        if (!segThinkingActive) {
          const sx = dx + segSeedNorm.x * dw;
          const sy = dy + segSeedNorm.y * dh;
          const rr = 11 + Math.sin(t * 0.0045) * 2.0;
          segCtx.strokeStyle = "rgba(255, 255, 255, 0.78)";
          segCtx.lineWidth = 1.4;
          segCtx.beginPath();
          segCtx.arc(sx, sy, rr, 0, Math.PI * 2);
          segCtx.stroke();
          segCtx.fillStyle = "#FF5630";
          segCtx.beginPath();
          segCtx.arc(sx, sy, 3.0, 0, Math.PI * 2);
          segCtx.fill();
        }
      }

      // ChatGPT Atlas-Inspired Perimeter Atmospheric Fade + Shimmering Dot-Matrix
      function renderAtlasHalo(t) {
        if (atlasMode === "off") return;
        const w = window.innerWidth;
        const h = window.innerHeight;
        atlasCtx.clearRect(0, 0, w, h);

        const isThinkingMode = atlasMode === "thinking";
        const intensity = isThinkingMode ? 1.0 : 0.34;
        const breath = 0.88 + 0.12 * Math.sin(t * 0.0024);

        // 1. Soft four-edge ChatGPT Atlas pearlescent orchid-rose atmospheric glow (clear center!)
        const edgeX = Math.max(72, w * 0.24);
        const edgeY = Math.max(88, h * 0.22);

        const topG = atlasCtx.createLinearGradient(0, 0, 0, edgeY);
        topG.addColorStop(0, "rgba(202, 146, 232, " + (0.48 * intensity * breath).toFixed(3) + ")");
        topG.addColorStop(0.55, "rgba(166, 114, 206, " + (0.16 * intensity * breath).toFixed(3) + ")");
        topG.addColorStop(1, "rgba(166, 114, 206, 0)");
        atlasCtx.fillStyle = topG;
        atlasCtx.fillRect(0, 0, w, edgeY);

        const botG = atlasCtx.createLinearGradient(0, h, 0, h - edgeY * 1.15);
        botG.addColorStop(0, "rgba(218, 142, 186, " + (0.50 * intensity * breath).toFixed(3) + ")");
        botG.addColorStop(0.55, "rgba(170, 112, 198, " + (0.18 * intensity * breath).toFixed(3) + ")");
        botG.addColorStop(1, "rgba(170, 112, 198, 0)");
        atlasCtx.fillStyle = botG;
        atlasCtx.fillRect(0, h - edgeY * 1.15, w, edgeY * 1.15);

        const leftG = atlasCtx.createLinearGradient(0, 0, edgeX, 0);
        leftG.addColorStop(0, "rgba(198, 142, 228, " + (0.46 * intensity * breath).toFixed(3) + ")");
        leftG.addColorStop(0.6, "rgba(154, 108, 194, " + (0.14 * intensity * breath).toFixed(3) + ")");
        leftG.addColorStop(1, "rgba(154, 108, 194, 0)");
        atlasCtx.fillStyle = leftG;
        atlasCtx.fillRect(0, 0, edgeX, h);

        const rightG = atlasCtx.createLinearGradient(w, 0, w - edgeX, 0);
        rightG.addColorStop(0, "rgba(212, 152, 236, " + (0.48 * intensity * breath).toFixed(3) + ")");
        rightG.addColorStop(0.6, "rgba(162, 114, 202, " + (0.15 * intensity * breath).toFixed(3) + ")");
        rightG.addColorStop(1, "rgba(162, 114, 202, 0)");
        atlasCtx.fillStyle = rightG;
        atlasCtx.fillRect(w - edgeX, 0, edgeX, h);

        // Luminous top-right lavender & bottom-right warm rose-amber corner blooms
        for (const [cx, cy, rgb] of [
          [w, 0, "228, 184, 255"],
          [0, h, "236, 156, 178"],
          [w, h, "248, 168, 152"],
        ]) {
          const cg = atlasCtx.createRadialGradient(cx, cy, 4, cx, cy, Math.min(w, h) * 0.56);
          cg.addColorStop(0, "rgba(" + rgb + ", " + (0.42 * intensity).toFixed(3) + ")");
          cg.addColorStop(1, "rgba(" + rgb + ", 0)");
          atlasCtx.fillStyle = cg;
          atlasCtx.fillRect(0, 0, w, h);
        }

        // 2. Living Shimmering ChatGPT-Atlas Perimeter Micro-Dot Matrix (full shimmer while thinking; quiet calm during review)
        if (!isThinkingMode) return;
        const step = 9;
        const phase = t * 0.0030;
        for (let y = 4; y < h; y += step) {
          const dyEdge = Math.min(y / h, (h - y) / h);
          for (let x = 4; x < w; x += step) {
            const dxEdge = Math.min(x / w, (w - x) / w);
            const minEdge = Math.min(dxEdge, dyEdge);
            const cornerProx = Math.max(0, 1.0 - Math.hypot(dxEdge, dyEdge) / 0.36);
            const bandProx = Math.max(0, 1.0 - minEdge / 0.19);
            let edgeFactor = Math.max(Math.pow(bandProx, 1.55), Math.pow(cornerProx, 1.45));
            if (edgeFactor < 0.06) continue;
            // Carve a soft whisper-clean clearing behind the bottom-center shimmering thinking label
            const normX = (x - w * 0.5) / Math.max(150, w * 0.34);
            const normY = (y - (h - 68)) / 62;
            const dockDist = Math.hypot(normX, normY);
            if (dockDist < 1.35) {
              edgeFactor *= Math.max(0, (dockDist - 0.65) / 0.70);
            }
            if (edgeFactor < 0.05) continue;
            const wave = 0.5 + 0.5 * Math.sin(x * 0.052 + y * 0.036 - phase) * Math.cos(x * 0.028 - y * 0.046 + phase * 0.78);
            const alpha = edgeFactor * (0.20 + 0.80 * wave) * intensity;
            if (alpha < 0.07) continue;
            const sparkle = wave > 0.78;
            atlasCtx.fillStyle = sparkle
              ? "rgba(255, 252, 255, " + Math.min(0.98, alpha * 1.25).toFixed(2) + ")"
              : "rgba(232, 198, 255, " + Math.min(0.92, alpha).toFixed(2) + ")";
            const dotR = sparkle ? 1.45 : 1.0;
            atlasCtx.fillRect(x - dotR, y - dotR, dotR * 2, dotR * 2);
          }
        }
      }

      function canvasToSanitizedBlob(canvas) {
        return new Promise((resolve, reject) => {
          function tryEncode(mime, qualities, idx) {
            if (idx >= qualities.length) {
              if (mime === "image/webp") {
                tryEncode("image/jpeg", [0.84, 0.72, 0.60, 0.48], 0);
              } else {
                reject(new Error("Could not prepare photo"));
              }
              return;
            }
            const q = qualities[idx];
            canvas.toBlob((blob) => {
              if (!blob) {
                tryEncode(mime, qualities, idx + 1);
                return;
              }
              if (mime === "image/webp" && blob.type !== "image/webp") {
                tryEncode("image/jpeg", [0.84, 0.72, 0.60, 0.48], 0);
                return;
              }
              if (blob.size <= MAX_UPLOAD_SAFE_BYTES) {
                resolve(blob);
              } else {
                tryEncode(mime, qualities, idx + 1);
              }
            }, mime, q);
          }
          tryEncode("image/webp", [0.82, 0.68, 0.54], 0);
        });
      }

      function drawSourceOntoNeutralMatte(src, srcW, srcH) {
        // Full-bleed square cover onto rawCaptureCanvas so on-device segmentation reads pure photo pixels (zero letterbox bars!)
        const coverScale = Math.max(784 / Math.max(1, srcW), 784 / Math.max(1, srcH));
        const cw = Math.max(1, Math.round(srcW * coverScale));
        const ch = Math.max(1, Math.round(srcH * coverScale));
        const cx = Math.round((784 - cw) / 2);
        const cy = Math.round((784 - ch) / 2);

        rawCaptureCtx.fillStyle = "#808080";
        rawCaptureCtx.fillRect(0, 0, 784, 784);
        rawCaptureCtx.drawImage(src, cx, cy, cw, ch);

        previewCtx.fillStyle = "#808080";
        previewCtx.fillRect(0, 0, 784, 784);
        previewCtx.drawImage(src, cx, cy, cw, ch);
        lastCaptureWasRealPhoto = true;
      }

      async function preparePhotoFileForSegReview(file) {
        let imgSource = null;
        let cleanup = null;
        if (typeof createImageBitmap === "function") {
          imgSource = await createImageBitmap(file);
          cleanup = () => { if (typeof imgSource.close === "function") imgSource.close(); };
        } else {
          const url = URL.createObjectURL(file);
          imgSource = await new Promise((resolve, reject) => {
            const im = new Image();
            im.onload = () => resolve(im);
            im.onerror = () => reject(new Error("Could not read photo"));
            im.src = url;
          });
          cleanup = () => URL.revokeObjectURL(url);
        }
        try {
          drawSourceOntoNeutralMatte(imgSource, imgSource.width || 784, imgSource.height || 784);
        } finally {
          if (cleanup) cleanup();
        }
        openSegReview("scanmon_capture.webp");
      }

      function prepareLiveVideoForSegReview() {
        const vw = liveVideo.videoWidth || 784;
        const vh = liveVideo.videoHeight || 784;
        drawSourceOntoNeutralMatte(liveVideo, vw, vh);
        openSegReview("scanmon_capture.webp");
      }

      async function synthesizeDemoSpecimenBlob() {
        lastCaptureWasRealPhoto = false;
        const presets = [
          { name: "Terracotta Mug", primary: "#C85A38", accent: "#E9DFD2", shape: "mug", scale: 12 },
          { name: "Cobalt Copper Coil", primary: "#2B5FD9", accent: "#D98A42", shape: "coil", scale: 16 },
          { name: "Amber Glass Prism", primary: "#D89A2B", accent: "#F8F3E8", shape: "prism", scale: 14 },
          { name: "Sage Acoustic Bell", primary: "#2F7F60", accent: "#DCEAE3", shape: "bell", scale: 22 },
        ];
        const preset = presets[demoCycleIndex % presets.length];
        const jitter = (demoCycleIndex * 11) % 36;
        demoCycleIndex += 1;
        scaleCmHint = preset.scale;

        previewCtx.fillStyle = "#808080";
        previewCtx.fillRect(0, 0, 784, 784);

        if (preset.shape === "mug") {
          previewCtx.fillStyle = preset.primary;
          previewCtx.beginPath();
          previewCtx.roundRect(210, 190, 320, 410, 44);
          previewCtx.fill();
          previewCtx.strokeStyle = preset.primary;
          previewCtx.lineWidth = 42;
          previewCtx.beginPath();
          previewCtx.arc(545, 395, 86, -Math.PI / 2, Math.PI / 2);
          previewCtx.stroke();
          previewCtx.fillStyle = preset.accent;
          previewCtx.fillRect(226, 250 + jitter, 288, 56);
        } else if (preset.shape === "coil") {
          previewCtx.fillStyle = preset.primary;
          previewCtx.beginPath();
          previewCtx.roundRect(240, 150, 304, 484, 52);
          previewCtx.fill();
          previewCtx.fillStyle = preset.accent;
          for (let i = 0; i < 5; i += 1) {
            previewCtx.fillRect(256, 200 + i * 82 + (jitter % 14), 272, 26);
          }
        } else if (preset.shape === "prism") {
          previewCtx.fillStyle = preset.primary;
          previewCtx.beginPath();
          previewCtx.moveTo(392, 130);
          previewCtx.lineTo(610, 560);
          previewCtx.lineTo(174, 560);
          previewCtx.closePath();
          previewCtx.fill();
          previewCtx.fillStyle = preset.accent;
          previewCtx.beginPath();
          previewCtx.moveTo(392, 178 + jitter);
          previewCtx.lineTo(492, 510);
          previewCtx.lineTo(292, 510);
          previewCtx.closePath();
          previewCtx.fill();
        } else {
          previewCtx.fillStyle = preset.primary;
          previewCtx.beginPath();
          previewCtx.arc(392, 340, 185, Math.PI, 0);
          previewCtx.lineTo(610, 580);
          previewCtx.lineTo(174, 580);
          previewCtx.closePath();
          previewCtx.fill();
          previewCtx.fillStyle = preset.accent;
          previewCtx.fillRect(205, 480 - jitter, 374, 42);
        }

        const blob = await canvasToSanitizedBlob(previewCanvas);
        rawCaptureCtx.drawImage(previewCanvas, 0, 0, 784, 784);
        return { blob, label: preset.name };
      }

      function rgbTupleToHex(rgb) {
        if (!Array.isArray(rgb) || rgb.length < 3) return "#D9744A";
        const parts = rgb.slice(0, 3).map((v) => {
          const n = Math.max(0, Math.min(255, Math.round(Number(v) * 255)));
          return n.toString(16).padStart(2, "0").toUpperCase();
        });
        return "#" + parts.join("");
      }

      function collectFourSwatches(bp) {
        const out = [];
        const card = bp && bp.origin_swatch_card;
        if (card && Array.isArray(card.swatch_hex_colors)) {
          for (const hex of card.swatch_hex_colors) {
            if (typeof hex === "string" && HEX_RE.test(hex)) out.push(hex.toUpperCase());
          }
        }
        const su = bp && bp.shader_uniforms;
        if (su) {
          for (const c of [rgbTupleToHex(su.albedo_primary_rgb), rgbTupleToHex(su.albedo_secondary_rgb), rgbTupleToHex(su.accent_rgb), "#F5F2EC"]) {
            if (out.length >= 4) break;
            if (!out.includes(c)) out.push(c);
          }
        }
        while (out.length < 4) out.push("#D9744A");
        return out.slice(0, 4);
      }

      function paintSpecimenCardArt(swatches, bp) {
        const w = specimenArtCanvas.width;
        const h = specimenArtCanvas.height;
        const c1 = swatches[0] || "#D9744A";
        const c2 = swatches[1] || "#EFE6DA";
        const c3 = swatches[2] || "#3B82F6";

        const grad = specimenArtCtx.createRadialGradient(w * 0.5, h * 0.40, 24, w * 0.5, h * 0.48, w * 0.72);
        grad.addColorStop(0, c1);
        grad.addColorStop(0.65, "#1E1B1A");
        grad.addColorStop(1, "#0D0F14");
        specimenArtCtx.fillStyle = grad;
        specimenArtCtx.fillRect(0, 0, w, h);

        // Pick best visual: player's actual photographed object OR real Metal 4.0 sculpted 3D studio portrait
        const sid = String((bp && (bp.species_id || bp.display_name)) || "").toLowerCase();
        let studioImg = PORTRAIT_IMGS.kilnmug;
        if (sid.includes("volt") || sid.includes("coil") || sid.includes("copper")) {
          studioImg = PORTRAIT_IMGS.voltcoil;
        } else if (sid.includes("shutter") || sid.includes("prism") || sid.includes("lens") || sid.includes("bell")) {
          studioImg = PORTRAIT_IMGS.shutterhop;
        }

        const drawCover = (imgObj) => {
          const iw = imgObj.naturalWidth || imgObj.width || 1;
          const ih = imgObj.naturalHeight || imgObj.height || 1;
          const sc = Math.max(w / iw, h / ih);
          const dw = iw * sc;
          const dh = ih * sc;
          specimenArtCtx.drawImage(imgObj, (w - dw) * 0.5, (h - dh) * 0.5, dw, dh);
        };

        if (lastCaptureWasRealPhoto && previewCanvas.width > 0) {
          drawCover(previewCanvas);
        } else if (studioImg && studioImg.complete && studioImg.naturalWidth > 0) {
          drawCover(studioImg);
        } else {
          // Fallback crisp optical emblem while decoding
          specimenArtCtx.strokeStyle = "rgba(255, 255, 255, 0.24)";
          specimenArtCtx.lineWidth = 2;
          specimenArtCtx.beginPath();
          specimenArtCtx.arc(w * 0.5, h * 0.44, 118, 0, Math.PI * 2);
          specimenArtCtx.stroke();
          specimenArtCtx.fillStyle = c2;
          specimenArtCtx.beginPath();
          specimenArtCtx.arc(w * 0.5, h * 0.44, 52, 0, Math.PI * 2);
          specimenArtCtx.fill();
        }

        // Subtle Leica optical aperture corner ticks & bottom editorial vignette
        const vig = specimenArtCtx.createLinearGradient(0, h * 0.58, 0, h);
        vig.addColorStop(0, "rgba(10, 11, 15, 0)");
        vig.addColorStop(1, "rgba(10, 11, 15, 0.84)");
        specimenArtCtx.fillStyle = vig;
        specimenArtCtx.fillRect(0, h * 0.58, w, h * 0.42);

        specimenArtCtx.strokeStyle = "rgba(255, 255, 255, 0.24)";
        specimenArtCtx.lineWidth = 1.4;
        const m = 18;
        const l = 16;
        for (const [cx, cy, sx, sy] of [[m, m, 1, 1], [w - m, m, -1, 1]]) {
          specimenArtCtx.beginPath();
          specimenArtCtx.moveTo(cx, cy + sy * l);
          specimenArtCtx.lineTo(cx, cy);
          specimenArtCtx.lineTo(cx + sx * l, cy);
          specimenArtCtx.stroke();
        }
        // Subtle top-right chromatic swatch pip
        specimenArtCtx.fillStyle = c3;
        specimenArtCtx.beginPath();
        specimenArtCtx.arc(w - 28, 28, 4.5, 0, Math.PI * 2);
        specimenArtCtx.fill();
      }

      function friendlyMaterialLabel(rawMat) {
        const clean = String(rawMat || "object").replace(/_/g, " ").trim();
        return clean.charAt(0).toUpperCase() + clean.slice(1);
      }

      function makeChannelSvg(channel, size) {
        const NS = "http" + "://www.w3.org/2000/svg";
        const svg = document.createElementNS(NS, "svg");
        svg.setAttribute("width", String(size));
        svg.setAttribute("height", String(size));
        svg.setAttribute("viewBox", "0 0 24 24");
        svg.setAttribute("fill", "none");
        svg.setAttribute("stroke", "currentColor");
        svg.setAttribute("stroke-width", "1.9");
        svg.setAttribute("stroke-linecap", "round");
        svg.setAttribute("stroke-linejoin", "round");

        const c = String(channel || "").toLowerCase();
        if (c === "fluid") {
          const p = document.createElementNS(NS, "path");
          p.setAttribute("d", "M12 2.69l5.66 5.66a8 8 0 1 1-11.31 0z");
          svg.appendChild(p);
        } else if (c === "electric") {
          const p = document.createElementNS(NS, "polygon");
          p.setAttribute("points", "13 2 3 14 12 14 11 22 21 10 12 10 13 2");
          svg.appendChild(p);
        } else if (c === "thermal") {
          const circle = document.createElementNS(NS, "circle");
          circle.setAttribute("cx", "12");
          circle.setAttribute("cy", "12");
          circle.setAttribute("r", "4");
          svg.appendChild(circle);
          for (const [x1, y1, x2, y2] of [[12, 2, 12, 5], [12, 19, 12, 22], [2, 12, 5, 12], [19, 12, 22, 12]]) {
            const ln = document.createElementNS(NS, "line");
            ln.setAttribute("x1", String(x1));
            ln.setAttribute("y1", String(y1));
            ln.setAttribute("x2", String(x2));
            ln.setAttribute("y2", String(y2));
            svg.appendChild(ln);
          }
        } else if (c === "acoustic") {
          for (const d of ["M9 9a4 4 0 0 1 6 0", "M6 6a8 8 0 0 1 12 0", "M12 14v5"]) {
            const p = document.createElementNS(NS, "path");
            p.setAttribute("d", d);
            svg.appendChild(p);
          }
        } else if (c === "optical") {
          const p = document.createElementNS(NS, "polygon");
          p.setAttribute("points", "12 3 21 19 3 19");
          svg.appendChild(p);
        } else {
          const p = document.createElementNS(NS, "polygon");
          p.setAttribute("points", "12 3 21 12 12 21 3 12");
          svg.appendChild(p);
        }
        return svg;
      }

      function buildRadialAbilityArc(abilities) {
        clearChildren(abilityPadGrid);
        const list = Array.isArray(abilities) && abilities.length > 0 ? abilities.slice(0, 4) : [
          { display_name: "Strike", channel_tags: ["Kinetic"] },
          { display_name: "Scald", channel_tags: ["Fluid"] },
          { display_name: "Vault", channel_tags: ["Electric"] },
          { display_name: "Surge", channel_tags: ["Thermal"] },
        ];

        const satClasses = ["orb-1", "orb-2", "orb-3"];
        for (let i = 1; i < list.length && i <= 3; i += 1) {
          const abl = list[i];
          const ch = (Array.isArray(abl.channel_tags) && abl.channel_tags[0]) ? String(abl.channel_tags[0]) : "Kinetic";
          const btn = document.createElement("button");
          btn.type = "button";
          btn.className = "orb-sat " + satClasses[i - 1];
          btn.title = String(abl.display_name || "Move");
          btn.appendChild(makeChannelSvg(ch, 21));
          const cap = document.createElement("span");
          cap.className = "orb-cap";
          cap.textContent = String(abl.display_name || "Move").split(" ")[0];
          btn.appendChild(cap);
          btn.addEventListener("click", () => triggerCompiledAbility(abl, btn));
          abilityPadGrid.appendChild(btn);
        }

        // Primary large bottom-right orb
        const primary = list[0];
        const pCh = (Array.isArray(primary.channel_tags) && primary.channel_tags[0]) ? String(primary.channel_tags[0]) : "Kinetic";
        const pBtn = document.createElement("button");
        pBtn.type = "button";
        pBtn.className = "orb-primary";
        pBtn.title = String(primary.display_name || "Strike");
        pBtn.appendChild(makeChannelSvg(currentBoss && currentBoss.active ? "Electric" : pCh, 27));
        const pCap = document.createElement("span");
        pCap.className = "orb-cap";
        pCap.textContent = (currentBoss && currentBoss.active) ? "Strike" : String(primary.display_name || "Strike").split(" ")[0];
        pBtn.appendChild(pCap);
        pBtn.addEventListener("click", () => {
          if (currentBoss && currentBoss.active) {
            pBtn.classList.add("fired");
            setTimeout(() => pBtn.classList.remove("fired"), 200);
            sendBossStrikePulse(null);
          } else {
            triggerCompiledAbility(primary, pBtn);
          }
        });
        abilityPadGrid.appendChild(pBtn);
      }

      function renderHatchedSpecimen(scanResp) {
        const bp = scanResp.blueprint;
        currentScanResult = scanResp;
        currentBlueprint = bp;
        currentSwatches = collectFourSwatches(bp);

        const dispName = String(bp.display_name || bp.species_id || "Scanmon");
        const initials = dispName.slice(0, 2).toUpperCase();
        const tax = bp.taxonomy || {};
        const matLabel = friendlyMaterialLabel(tax.dominant_material || "everyday object");

        specimenNameEl.textContent = dispName;
        specimenMetaEl.textContent = matLabel;
        controllerCreatureSub.textContent = dispName;
        camPartnerInitials.textContent = initials;
        playAvatarBadge.textContent = initials;
        playAvatarBadge.style.backgroundColor = currentSwatches[0];
        btnBackToController.style.backgroundColor = currentSwatches[0];
        btnBackToController.classList.remove("hidden");

        const branch = String(scanResp.growth_branch || "");
        if (scanResp.first_discovery || branch === "FIRST_DISCOVERY_GENESIS") {
          discoveryBadgeEl.textContent = "★ First Discovery";
        } else if (branch === "MATERIAL_FORM_VARIANT" || tax.match_zone === "divergent_morph") {
          discoveryBadgeEl.textContent = "Material Form";
        } else {
          discoveryBadgeEl.textContent = "New Companion";
        }

        if (scanResp.enrichment && scanResp.enrichment.tagline) {
          specimenTaglineEl.textContent = scanResp.enrichment.tagline;
        } else {
          specimenTaglineEl.textContent = "Hatched from your " + matLabel.toLowerCase() + " and ready for Washington Square.";
        }

        clearChildren(swatchStripEl);
        for (const hex of currentSwatches.slice(0, 3)) {
          const dot = document.createElement("span");
          dot.className = "h-dot";
          if (HEX_RE.test(hex)) dot.style.backgroundColor = hex;
          swatchStripEl.appendChild(dot);
        }

        // Plain-language traits (Zero COH/POI/1000 PT jargon)
        clearChildren(specimenTraitsEl);
        const stats = (bp.combat_budget && bp.combat_budget.stats) ? bp.combat_budget.stats : {};
        const traitWords = [
          Number(stats.coherence_max || 72) >= 74 ? "Sturdy" : "Lively",
          (Array.isArray(bp.abilities) && bp.abilities[0] && bp.abilities[0].channel_tags && bp.abilities[0].channel_tags[0])
            ? String(bp.abilities[0].channel_tags[0])
            : "Kinetic",
          Number(stats.speed_rating || 68) >= 70 ? "Swift" : "Grounded",
        ];
        for (const word of traitWords) {
          const sp = document.createElement("span");
          sp.textContent = word;
          specimenTraitsEl.appendChild(sp);
        }

        paintSpecimenCardArt(currentSwatches, bp);
        buildRadialAbilityArc(bp.abilities || []);
        showScreen("reveal");
      }

      async function uploadSanitizedBlob(blob, filename) {
        btnSnapCamera.disabled = true;
        btnDemoHatch.disabled = true;
        btnIntroDemo.disabled = true;
        btnSegConfirm.disabled = true;
        setThinkingState(true);
        magicSweep.classList.add("bloom");

        const headers = {};
        const tok = getLanToken();
        if (tok) headers["Authorization"] = "Bearer " + tok;

        const form = new FormData();
        form.append("player_id", playerId);
        form.append("scale_cm_hint", String(scaleCmHint));
        form.append("file", blob, filename);

        try {
          const resp = await fetch("/v1/scans", { method: "POST", headers, body: form });
          if (!resp.ok) {
            let detail = "Could not hatch right now (" + resp.status + ")";
            try {
              const errJson = await resp.json();
              if (typeof errJson.detail === "string") detail = errJson.detail;
            } catch (_) {}
            if (resp.status === 401) {
              openRoomSheet(true);
              detail = "Enter the host passcode to join this room.";
            }
            throw new Error(detail);
          }
          const data = await resp.json();
          closeSegReview(false);
          renderHatchedSpecimen(data);
          connectOrSyncRoom();
        } catch (err) {
          setThinkingState(false);
          if (segReviewOpen) segConfirmDock.classList.add("open");
          showToast(err instanceof Error ? err.message : "Could not complete scan.", true);
        } finally {
          setTimeout(() => magicSweep.classList.remove("bloom"), 220);
          btnSnapCamera.disabled = false;
          btnDemoHatch.disabled = false;
          btnIntroDemo.disabled = false;
          btnSegConfirm.disabled = false;
        }
      }

      // --- Shared Room WebSocket Client ---
      function updatePeerCounterUI() {
        syncRoomLabels();
        clearChildren(rosterListEl);

        const selfRow = document.createElement("div");
        selfRow.className = "roster-row";
        const selfName = document.createElement("span");
        selfName.textContent = getCleanPlayerName() + " (You)";
        const selfSp = document.createElement("span");
        selfSp.className = "roster-sp";
        selfSp.textContent = currentBlueprint ? (currentBlueprint.display_name || "Scanmon") : "Joining...";
        selfRow.appendChild(selfName);
        selfRow.appendChild(selfSp);
        rosterListEl.appendChild(selfRow);

        for (const peer of peersMap.values()) {
          const row = document.createElement("div");
          row.className = "roster-row";
          const info = document.createElement("div");
          info.className = "roster-info";
          const pName = document.createElement("span");
          pName.textContent = (peer.pioneer_badge ? "★ " : "") + (peer.player_name || peer.player_id);
          const pSp = document.createElement("span");
          pSp.className = "roster-sp";
          pSp.textContent = peer.species_name || "Exploring";
          info.appendChild(pName);
          info.appendChild(pSp);
          row.appendChild(info);

          const duelBtn = document.createElement("button");
          duelBtn.type = "button";
          duelBtn.className = "btn-duel-peer";
          duelBtn.textContent = "DUEL";
          duelBtn.disabled = Boolean(activePvpMatch);
          duelBtn.addEventListener("click", () => {
            sendPvpChallenge(peer.player_id, peer.player_name || peer.player_id);
            closeRoomSheet();
          });
          row.appendChild(duelBtn);
          rosterListEl.appendChild(row);
        }

        // Quick 1-tap Duel action button in Play screen whenever peers are live & plaza is calm
        const peerList = Array.from(peersMap.values());
        const canQuickDuel = peerList.length > 0 && !activePvpMatch && !(currentBoss && currentBoss.active);
        btnQuickDuel.classList.toggle("hidden", !canQuickDuel);
        if (peerList.length === 1) {
          btnQuickDuel.textContent = "DUEL " + String(peerList[0].player_name || "SCOUT").slice(0, 10).toUpperCase();
        } else if (peerList.length > 1) {
          btnQuickDuel.textContent = "DUEL (" + peerList.length + " LIVE)";
        }
      }

      function renderPvpLeaderboard(entries) {
        pvpLeaderboard = Array.isArray(entries) ? entries : [];
        clearChildren(pvpLeaderboardList);
        if (pvpLeaderboard.length === 0) {
          pvpLeaderboardBlock.classList.add("hidden");
          return;
        }
        pvpLeaderboardBlock.classList.remove("hidden");
        for (let i = 0; i < Math.min(8, pvpLeaderboard.length); i += 1) {
          const item = pvpLeaderboard[i];
          const row = document.createElement("div");
          row.className = "roster-row";
          const left = document.createElement("span");
          left.textContent = (i + 1) + ". " + String(item.player_name || "Scout");
          const right = document.createElement("span");
          right.className = "roster-sp";
          const streakTxt = Number(item.ko_streak || 0) >= 2 ? (" · " + item.ko_streak + " STREAK") : "";
          right.textContent = String(item.wins || 0) + "W-" + String(item.losses || 0) + "L" + streakTxt;
          row.appendChild(left);
          row.appendChild(right);
          pvpLeaderboardList.appendChild(row);
        }
      }

      function isLocalInPvpMatch() {
        if (!activePvpMatch) return false;
        const fa = activePvpMatch.fighter_a;
        const fb = activePvpMatch.fighter_b;
        return Boolean((fa && fa.player_id === playerId) || (fb && fb.player_id === playerId));
      }

      function sendPvpChallenge(targetPlayerId, targetName) {
        if (!wsConnected) {
          showToast("Connect to room first to duel.", true);
          return;
        }
        sendWsJson({
          type: "pvp_challenge_send",
          target_player_id: String(targetPlayerId),
          city_id: activeDistrict || "nyc_manhattan_lower",
        });
        showToast("Challenged " + String(targetName || "Scout") + " to a Battle Court duel!", false);
      }

      function renderIncomingPvpChallenge(ch) {
        if (!ch || ch.target_id !== playerId || activePvpMatch) {
          incomingPvpChallenge = null;
          pvpChallengeBanner.classList.add("hidden");
          return;
        }
        incomingPvpChallenge = ch;
        const cName = String(ch.challenger_name || "Scout");
        const cSp = String(ch.challenger_species || "Scanmon");
        pvpChallengeText.textContent = cName + " (" + cSp + ") challenges you to a 1v1 Battle Court duel!";
        pvpChallengeBanner.classList.remove("hidden");
      }

      function renderActivePvpMatch(matchData, latestEv) {
        if (!matchData || typeof matchData !== "object") {
          activePvpMatch = null;
          pvpMatchHud.classList.add("hidden");
          coopBossBanner.classList.remove("hidden");
          updatePeerCounterUI();
          return;
        }
        activePvpMatch = matchData;
        incomingPvpChallenge = null;
        pvpChallengeBanner.classList.add("hidden");
        pvpResultStrip.classList.add("hidden");
        coopBossBanner.classList.add("hidden");
        pvpMatchHud.classList.remove("hidden");

        const fa = matchData.fighter_a || {};
        const fb = matchData.fighter_b || {};
        const localFighting = isLocalInPvpMatch();
        pvpMatchRoleLbl.textContent = localFighting ? "BATTLE COURT · YOUR LIVE 1V1" : "BATTLE COURT · SPECTATING LIVE";
        btnPvpForfeit.classList.toggle("hidden", !localFighting);

        const aMaxHp = Math.max(1, Number(fa.hp_max || 120));
        const aHp = Math.max(0, Math.min(aMaxHp, Number(fa.hp !== undefined ? fa.hp : aMaxHp)));
        const aMaxPoise = Math.max(1, Number(fa.poise_max || 80));
        const aPoise = Math.max(0, Math.min(aMaxPoise, Number(fa.poise !== undefined ? fa.poise : aMaxPoise)));
        pvpAName.textContent = String(fa.player_name || "Fighter A") + (fa.player_id === playerId ? " (YOU)" : "");
        pvpASpecies.textContent = String(fa.species_name || "Scanmon") + (fa.staggered ? " · BREAK!" : (fa.primed_tag ? " · " + String(fa.primed_tag).toUpperCase() : ""));
        pvpAHpFill.style.width = ((aHp / aMaxHp) * 100).toFixed(1) + "%";
        pvpAPoiseFill.style.width = ((aPoise / aMaxPoise) * 100).toFixed(1) + "%";
        pvpAHpNum.textContent = aHp + " / " + aMaxHp + " HP";

        const bMaxHp = Math.max(1, Number(fb.hp_max || 120));
        const bHp = Math.max(0, Math.min(bMaxHp, Number(fb.hp !== undefined ? fb.hp : bMaxHp)));
        const bMaxPoise = Math.max(1, Number(fb.poise_max || 80));
        const bPoise = Math.max(0, Math.min(bMaxPoise, Number(fb.poise !== undefined ? fb.poise : bMaxPoise)));
        pvpBName.textContent = String(fb.player_name || "Fighter B") + (fb.player_id === playerId ? " (YOU)" : "");
        pvpBSpecies.textContent = String(fb.species_name || "Scanmon") + (fb.staggered ? " · BREAK!" : (fb.primed_tag ? " · " + String(fb.primed_tag).toUpperCase() : ""));
        pvpBHpFill.style.width = ((bHp / bMaxHp) * 100).toFixed(1) + "%";
        pvpBPoiseFill.style.width = ((bPoise / bMaxPoise) * 100).toFixed(1) + "%";
        pvpBHpNum.textContent = bHp + " / " + bMaxHp + " HP";

        const ev = latestEv || matchData.last_event;
        if (ev && typeof ev === "object") {
          const tags = [];
          if (ev.reaction_id) tags.push(String(ev.reaction_id).replace(/_/g, " "));
          if (ev.stagger_triggered) tags.push("POISE BREAK!");
          else if (ev.was_staggered) tags.push("1.5x BREAK HIT");
          const suffix = tags.length > 0 ? (" · " + tags.join(" · ")) : "";
          pvpEventStrip.textContent = String(ev.attacker_name || "Scout") + " landed " + String(ev.ability_name || "Strike") + " (-" + String(ev.effective_damage || 0) + " HP)" + suffix;
          pvpMatchStatusLbl.textContent = tags.length > 0 ? tags[0] : "LIVE";
        } else {
          pvpEventStrip.textContent = localFighting ? "Tap your 4 ability orbs below to battle!" : "Live Battle Court duel underway!";
          pvpMatchStatusLbl.textContent = "FIGHT!";
        }
        updatePeerCounterUI();
      }

      function renderPvpMatchEnded(summary) {
        activePvpMatch = null;
        pvpMatchHud.classList.add("hidden");
        coopBossBanner.classList.remove("hidden");
        if (Array.isArray(summary.leaderboard)) renderPvpLeaderboard(summary.leaderboard);
        const wName = String(summary.winner_name || "Scout");
        const wSp = String(summary.winner_species || "Scanmon");
        const reasonTag = summary.reason === "forfeit" ? " (Forfeit)" : (summary.reason === "disconnect" ? " (Disconnect)" : " (KO)");
        pvpResultStrip.textContent = "★ " + wName + " (" + wSp + ") WINS!" + reasonTag;
        pvpResultStrip.classList.remove("hidden");
        if (pvpResultTimer) clearTimeout(pvpResultTimer);
        pvpResultTimer = setTimeout(() => pvpResultStrip.classList.add("hidden"), 5500);
        updatePeerCounterUI();
      }

      function renderBossContributors(topList, contribMap) {
        clearChildren(bossContributorsRow);
        let entries = [];
        if (Array.isArray(topList) && topList.length > 0) {
          entries = topList.slice(0, 3);
        } else if (contribMap && typeof contribMap === "object") {
          entries = Object.keys(contribMap)
            .map((k) => ({ callsign: k, damage: Number(contribMap[k] || 0) }))
            .sort((a, b) => b.damage - a.damage)
            .slice(0, 3);
        }
        if (entries.length === 0) {
          bossContributorsRow.classList.add("hidden");
          return;
        }
        for (const item of entries) {
          const chip = document.createElement("span");
          chip.textContent = String(item.callsign || "SCOUT") + " " + String(Math.max(0, Math.round(Number(item.damage || 0))));
          bossContributorsRow.appendChild(chip);
        }
        bossContributorsRow.classList.remove("hidden");
      }

      function renderCommunityMilestone(milestone) {
        if (!milestone || typeof milestone !== "object") return;
        const totalDmg = Math.max(0, Math.round(Number(milestone.total_damage || 0)));
        const wpBroken = Math.max(0, Math.round(Number(milestone.weakpoints_broken || 0)));
        const cleared = Math.max(0, Math.round(Number(milestone.raids_cleared || 0)));
        const tiers = [2500, 5000, 10000, 25000, 50000];
        let nextGoal = tiers[tiers.length - 1];
        for (const t of tiers) {
          if (totalDmg < t) { nextGoal = t; break; }
        }
        bossMilestoneGoal.textContent = totalDmg + " / " + nextGoal;
        bossMilestoneFill.style.width = Math.max(0, Math.min(100, (totalDmg / Math.max(1, nextGoal)) * 100)).toFixed(1) + "%";
        clearChildren(bossMilestoneChips);
        for (const txt of ["BREAKS " + wpBroken, "CLEARS " + cleared]) {
          const sp = document.createElement("span");
          sp.textContent = txt;
          bossMilestoneChips.appendChild(sp);
        }
        bossMilestoneBox.classList.toggle("hidden", totalDmg <= 0 && wpBroken <= 0);
      }

      function syncStrikeButtonLabel(weakpoints) {
        let activeLabel = "";
        if (Array.isArray(weakpoints) && selectedWeakpointId) {
          for (const wp of weakpoints) {
            if (wp && wp.id === selectedWeakpointId && !wp.broken) {
              activeLabel = String(wp.label || wp.id);
              break;
            }
          }
        }
        btnCoopStrike.textContent = activeLabel ? ("STRIKE " + activeLabel.toUpperCase()) : "CO-OP STRIKE";
      }

      function renderBossWeakpoints(weakpoints) {
        clearChildren(bossWeakpointsGrid);
        if (!Array.isArray(weakpoints) || weakpoints.length === 0) {
          bossWeakpointsWrap.classList.add("hidden");
          selectedWeakpointId = null;
          syncStrikeButtonLabel([]);
          return;
        }
        const intact = weakpoints.filter((w) => w && !w.broken);
        if (intact.length === 0) {
          selectedWeakpointId = null;
        } else if (!intact.some((w) => w.id === selectedWeakpointId)) {
          selectedWeakpointId = String(intact[0].id);
        }
        for (const wp of weakpoints) {
          if (!wp || typeof wp !== "object") continue;
          const wpId = String(wp.id || "");
          const wpLabel = String(wp.label || wpId || "Target");
          const wpMax = Math.max(1, Number(wp.max_hp || 300));
          const wpHp = Math.max(0, Math.min(wpMax, Number(wp.hp !== undefined ? wp.hp : wpMax)));
          const isBroken = Boolean(wp.broken) || wpHp <= 0;
          const isSelected = !isBroken && wpId === selectedWeakpointId;

          const btn = document.createElement("button");
          btn.type = "button";
          btn.className = "sky-wp-btn" + (isBroken ? " broken" : (isSelected ? " selected" : ""));
          btn.disabled = isBroken;
          btn.dataset.weakpointId = wpId;

          const nameSpan = document.createElement("span");
          nameSpan.textContent = wpLabel;
          const hpSpan = document.createElement("span");
          hpSpan.className = "sky-wp-hp";
          hpSpan.textContent = isBroken ? "BROKEN" : (wpHp + "/" + wpMax);
          btn.appendChild(nameSpan);
          btn.appendChild(hpSpan);

          if (!isBroken) {
            btn.addEventListener("click", () => {
              const already = selectedWeakpointId === wpId;
              selectedWeakpointId = wpId;
              if (currentBoss && Array.isArray(currentBoss.weakpoints)) renderBossWeakpoints(currentBoss.weakpoints);
              if (already) sendBossStrikePulse(wpId);
            });
          }
          bossWeakpointsGrid.appendChild(btn);
        }
        bossWeakpointsWrap.classList.remove("hidden");
        syncStrikeButtonLabel(weakpoints);
      }

      function renderBossWeakpointBroken(ev) {
        const lbl = String(ev.weakpoint_label || ev.weakpoint_id || "Weakpoint");
        const breaker = String(ev.broken_by_name || "Squad");
        bossShatterStrip.textContent = lbl + " shattered by " + breaker + " · 2× Break!";
        bossShatterStrip.classList.remove("hidden");
        if (shatterTimer) clearTimeout(shatterTimer);
        shatterTimer = setTimeout(() => bossShatterStrip.classList.add("hidden"), 4000);
        if (Array.isArray(ev.weakpoints)) {
          if (currentBoss) currentBoss.weakpoints = ev.weakpoints;
          renderBossWeakpoints(ev.weakpoints);
        }
        if (ev.community_milestone) renderCommunityMilestone(ev.community_milestone);
      }

      function renderBossRaidState(boss) {
        if (!boss || typeof boss !== "object" || !boss.active) {
          currentBoss = boss && typeof boss === "object" ? boss : null;
          selectedWeakpointId = null;
          coopBossBanner.classList.remove("staggered");
          bossLiveDot.classList.add("hidden");
          bossNameLabel.textContent = "WASHINGTON SQUARE";
          bossMaterialBadge.textContent = "CALM";
          bossHpReadout.classList.add("hidden");
          bossChainBadge.classList.add("hidden");
          bossStaggerBadge.classList.add("hidden");
          bossBarsWrap.classList.add("hidden");
          bossWeakpointsWrap.classList.add("hidden");
          if (boss && boss.community_milestone) renderCommunityMilestone(boss.community_milestone);
          btnSummonRaid.classList.remove("hidden");
          btnCoopStrike.classList.add("hidden");
          if (currentBlueprint) buildRadialAbilityArc(currentBlueprint.abilities || []);
          return;
        }

        currentBoss = boss;
        bossVictoryStrip.classList.add("hidden");
        bossLiveDot.classList.remove("hidden");
        bossNameLabel.textContent = String(boss.display_name || "KAIJU ANOMALY");
        bossMaterialBadge.textContent = String(boss.material_family || "").replace(/_/g, " ").toUpperCase();

        const maxHp = Math.max(1, Number(boss.max_hp || 1200));
        const hp = Math.max(0, Math.min(maxHp, Number(boss.hp !== undefined ? boss.hp : maxHp)));
        const maxPoise = Math.max(1, Number(boss.max_poise || 400));
        const poise = Math.max(0, Math.min(maxPoise, Number(boss.poise !== undefined ? boss.poise : maxPoise)));
        const chainCount = Math.max(0, Math.round(Number(boss.coop_chain_count || 0)));
        const isStaggered = Boolean(boss.staggered);

        bossHpReadout.textContent = hp + " / " + maxHp;
        bossHpReadout.classList.remove("hidden");
        bossHpFill.style.width = ((hp / maxHp) * 100).toFixed(1) + "%";
        bossPoiseFill.style.width = (isStaggered ? 100 : (poise / maxPoise) * 100).toFixed(1) + "%";

        if (chainCount > 0) {
          bossChainBadge.textContent = "CHAIN x" + chainCount;
          bossChainBadge.classList.remove("hidden");
        } else {
          bossChainBadge.classList.add("hidden");
        }

        coopBossBanner.classList.toggle("staggered", isStaggered);
        bossStaggerBadge.classList.toggle("hidden", !isStaggered);
        bossBarsWrap.classList.remove("hidden");
        renderBossWeakpoints(boss.weakpoints || []);
        renderBossContributors(boss.top_contributors, boss.contributors);
        if (boss.community_milestone) renderCommunityMilestone(boss.community_milestone);
        btnSummonRaid.classList.add("hidden");
        btnCoopStrike.classList.remove("hidden");
        if (currentBlueprint) buildRadialAbilityArc(currentBlueprint.abilities || []);
      }

      function renderBossDefeated(summary) {
        currentBoss = null;
        selectedWeakpointId = null;
        coopBossBanner.classList.remove("staggered");
        bossLiveDot.classList.add("hidden");
        const xp = Number(summary.reward_xp || 150);
        bossNameLabel.textContent = String(summary.display_name || "KAIJU") + " CLEARED";
        bossMaterialBadge.textContent = "+" + String(xp) + " XP";
        bossHpReadout.classList.add("hidden");
        bossChainBadge.classList.add("hidden");
        bossStaggerBadge.classList.add("hidden");
        bossBarsWrap.classList.add("hidden");
        bossWeakpointsWrap.classList.add("hidden");
        renderBossContributors(summary.top_contributors, summary.contributors);
        if (summary.community_milestone) renderCommunityMilestone(summary.community_milestone);
        bossVictoryStrip.textContent = "Victory! Final blow by " + String(summary.defeated_by_name || "Squad") + " · +" + xp + " XP";
        bossVictoryStrip.classList.remove("hidden");
        btnSummonRaid.classList.remove("hidden");
        btnCoopStrike.classList.add("hidden");
        if (currentBlueprint) buildRadialAbilityArc(currentBlueprint.abilities || []);
      }

      function resolvePrimaryChannel() {
        const VALID_CH = ["Kinetic", "Electric", "Thermal", "Fluid", "Acoustic", "Optical"];
        if (currentBlueprint && Array.isArray(currentBlueprint.abilities) && currentBlueprint.abilities.length > 0) {
          const tags = currentBlueprint.abilities[0].channel_tags;
          if (Array.isArray(tags) && tags.length > 0 && VALID_CH.includes(String(tags[0]))) {
            return String(tags[0]);
          }
        }
        return "Kinetic";
      }

      function sendBossSpawnRequest() {
        sendWsJson({ type: "boss_spawn_event", city_id: activeDistrict || "nyc_manhattan_lower" });
      }

      function sendBossStrikePulse(explicitWeakpointId) {
        const targetWp = (typeof explicitWeakpointId === "string" && explicitWeakpointId) ? explicitWeakpointId : selectedWeakpointId;
        const payload = {
          type: "boss_damage_event",
          damage: 56,
          poise_damage: 36,
          channel: resolvePrimaryChannel(),
          city_id: activeDistrict || "nyc_manhattan_lower",
        };
        if (targetWp) payload.weakpoint_id = targetWp;
        sendWsJson(payload);
        spawnWorldBurst(0.5, 0.44, "#FF5630");
        btnCoopStrike.classList.add("pulsing");
        setTimeout(() => btnCoopStrike.classList.remove("pulsing"), 220);
      }

      function sendWsJson(obj) {
        if (!ws || ws.readyState !== WebSocket.OPEN) return false;
        try { ws.send(JSON.stringify(obj)); return true; } catch (_) { return false; }
      }

      function sendCurrentBlueprint() {
        if (!currentBlueprint) return;
        sendWsJson({
          type: "blueprint_update",
          blueprint: currentBlueprint,
          pioneer_badge: Boolean(currentScanResult && currentScanResult.first_discovery),
        });
      }

      function sendLocomotionState(vx, vz, animState) {
        const stats = currentBlueprint && currentBlueprint.combat_budget && currentBlueprint.combat_budget.stats;
        sendWsJson({
          type: "state_update",
          pos: [Math.round(pos.x * 1000) / 1000, pos.y, Math.round(pos.z * 1000) / 1000],
          yaw: Math.round(yaw * 1000) / 1000,
          vel: [Math.round(vx * 1000) / 1000, Math.round(vz * 1000) / 1000],
          anim_state: animState,
          coherence: stats ? Number(stats.coherence_max || 75) : 75,
          poise: stats ? Number(stats.poise_max || 74) : 74,
          district: activeDistrict,
        });
      }

      function connectOrSyncRoom() {
        const targetRoom = getCleanRoomCode();
        if (ws && ws.readyState === WebSocket.OPEN && activeRoomCode === targetRoom) {
          sendCurrentBlueprint();
          sendLocomotionState(0, 0, "Idle_Breath");
          updatePeerCounterUI();
          return;
        }
        activeRoomCode = targetRoom;
        openRoomSocket();
      }

      function openRoomSocket() {
        if (reconnectTimer) { clearTimeout(reconnectTimer); reconnectTimer = null; }
        if (pingTimer) { clearInterval(pingTimer); pingTimer = null; }
        if (ws) { try { ws.onclose = null; ws.close(); } catch (_) {} ws = null; }

        const proto = window.location.protocol === "https:" ? "wss:" : "ws:";
        const cleanName = getCleanPlayerName();
        const isPioneer = Boolean(currentScanResult && currentScanResult.first_discovery);
        const q = new URLSearchParams();
        q.set("player_id", playerId);
        q.set("player_name", cleanName);
        q.set("name", cleanName);
        if (isPioneer) q.set("pioneer_badge", "true");
        const tok = getLanToken();
        if (tok) q.set("token", tok);

        const wsUrl = proto + "//" + window.location.host + "/v1/rooms/" + encodeURIComponent(activeRoomCode) + "/ws?" + q.toString();
        wsConnDot.classList.add("dot-offline");

        const socket = new WebSocket(wsUrl);
        ws = socket;

        socket.addEventListener("open", () => {
          if (ws !== socket) return;
          wsConnected = true;
          wsConnDot.classList.remove("dot-offline");
          sendCurrentBlueprint();
          sendLocomotionState(0, 0, "Idle_Breath");
          sendWsJson({ type: "ping", client_time_ms: Date.now() });
          pingTimer = setInterval(() => sendWsJson({ type: "ping", client_time_ms: Date.now() }), 5000);
          startControlLoop();
        });

        socket.addEventListener("message", (ev) => {
          if (ws !== socket || typeof ev.data !== "string") return;
          let msg = null;
          try { msg = JSON.parse(ev.data); } catch (_) { return; }
          if (!msg || typeof msg !== "object") return;

          if (msg.type === "room_snapshot" || msg.type === "room_welcome") {
            peersMap.clear();
            if (typeof msg.district === "string" && msg.district) activeDistrict = msg.district;
            if (Array.isArray(msg.peers)) {
              for (const p of msg.peers) {
                if (p && p.player_id && p.player_id !== playerId) peersMap.set(p.player_id, p);
              }
            }
            roomPlayerCount = Number(msg.player_count || (peersMap.size + 1));
            updatePeerCounterUI();
            if (msg.boss && typeof msg.boss === "object") renderBossRaidState(msg.boss);
            if (Array.isArray(msg.pvp_leaderboard)) renderPvpLeaderboard(msg.pvp_leaderboard);
            if (msg.active_pvp_match && typeof msg.active_pvp_match === "object") {
              renderActivePvpMatch(msg.active_pvp_match, msg.active_pvp_match.last_event);
            } else {
              renderActivePvpMatch(null, null);
              if (Array.isArray(msg.pending_pvp_challenges)) {
                const mine = msg.pending_pvp_challenges.find((c) => c && c.target_id === playerId);
                if (mine) renderIncomingPvpChallenge(mine);
              }
            }
          } else if (msg.type === "pvp_challenge_received") {
            if (msg.target_id === playerId) {
              renderIncomingPvpChallenge(msg);
              showToast(String(msg.challenger_name || "Scout") + " challenged you to a duel!", false);
            } else if (msg.challenger_id !== playerId) {
              showToast(String(msg.challenger_name || "Scout") + " challenged " + String(msg.target_name || "Scout") + "!", false);
            }
          } else if (msg.type === "pvp_challenge_declined") {
            if (incomingPvpChallenge && incomingPvpChallenge.challenge_id === msg.challenge_id) {
              renderIncomingPvpChallenge(null);
            }
            if (msg.challenger_id === playerId) {
              showToast(String(msg.target_name || "Scout") + " declined the duel.", false);
            }
          } else if (msg.type === "pvp_match_started") {
            if (Array.isArray(msg.leaderboard)) renderPvpLeaderboard(msg.leaderboard);
            renderActivePvpMatch(msg.match, null);
            const m = msg.match;
            if (m && m.fighter_a && m.fighter_a.player_id === playerId && Array.isArray(m.fighter_a.corner_pos)) {
              pos.x = Number(m.fighter_a.corner_pos[0] || -4.2);
              pos.z = Number(m.fighter_a.corner_pos[2] || 12.0);
              sendLocomotionState(0, 0, "Idle_Breath");
            } else if (m && m.fighter_b && m.fighter_b.player_id === playerId && Array.isArray(m.fighter_b.corner_pos)) {
              pos.x = Number(m.fighter_b.corner_pos[0] || 4.2);
              pos.z = Number(m.fighter_b.corner_pos[2] || 12.0);
              sendLocomotionState(0, 0, "Idle_Breath");
            }
            showToast("Battle Court Duel Started!", false);
          } else if (msg.type === "pvp_match_state") {
            renderActivePvpMatch(msg.match, msg.event);
            const norm = worldPosToScreenNorm(pos.x, pos.z);
            spawnWorldBurst(norm.nx, norm.ny, "#FF5630");
          } else if (msg.type === "pvp_match_ended") {
            renderPvpMatchEnded(msg);
          } else if (msg.type === "peer_joined") {
            if (msg.peer && msg.peer.player_id && msg.peer.player_id !== playerId) peersMap.set(msg.peer.player_id, msg.peer);
            roomPlayerCount = Number(msg.player_count || (peersMap.size + 1));
            updatePeerCounterUI();
          } else if (msg.type === "peer_blueprint_changed") {
            const existing = peersMap.get(msg.player_id) || { player_id: msg.player_id, player_name: msg.player_name };
            existing.species_name = msg.species_name || (msg.blueprint && msg.blueprint.display_name) || existing.species_name;
            existing.pioneer_badge = Boolean(msg.pioneer_badge);
            peersMap.set(msg.player_id, existing);
            updatePeerCounterUI();
          } else if (msg.type === "peer_state") {
            const existing = peersMap.get(msg.player_id);
            if (existing && Array.isArray(msg.pos)) existing.pos = msg.pos;
          } else if (msg.type === "boss_state_event") {
            renderBossRaidState(msg.boss || msg);
          } else if (msg.type === "boss_weakpoint_broken_event") {
            renderBossWeakpointBroken(msg);
          } else if (msg.type === "boss_defeated_event") {
            renderBossDefeated(msg);
          } else if (msg.type === "peer_left") {
            peersMap.delete(msg.player_id);
            roomPlayerCount = Number(msg.player_count || (peersMap.size + 1));
            updatePeerCounterUI();
          } else if (msg.type === "pong" && typeof msg.client_time_ms === "number") {
            pingPill.textContent = Math.max(1, Math.round(Date.now() - msg.client_time_ms)) + "ms";
          } else if (msg.type === "error" && msg.detail) {
            showToast(String(msg.detail), true);
          }
        });

        socket.addEventListener("close", (ev) => {
          if (ws !== socket) return;
          wsConnected = false;
          wsConnDot.classList.add("dot-offline");
          if (pingTimer) { clearInterval(pingTimer); pingTimer = null; }
          if (ev.code === 4401) {
            openRoomSheet(true);
            showToast("Host passcode needed to join this room.", true);
            return;
          }
          if (ev.code === 4408) {
            showToast("Room " + activeRoomCode + " is full.", true);
            return;
          }
          reconnectTimer = setTimeout(openRoomSocket, 2200);
        });
      }

      function triggerCompiledAbility(abl, btnEl) {
        const ch = (Array.isArray(abl.channel_tags) && abl.channel_tags[0]) ? String(abl.channel_tags[0]) : "Kinetic";
        const targeting = abl.envelope && abl.envelope.targeting ? abl.envelope.targeting : {};
        const radiusM = Math.max(0.6, Math.min(8.0, (Number(targeting.radius_mm || 2400) / 1000) || 2.4));
        const firstNode = abl.dag && Array.isArray(abl.dag.nodes) && abl.dag.nodes[0] ? abl.dag.nodes[0] : {};
        const magMilli = Number(firstNode.magnitude_milli || 2400);
        sendWsJson({
          type: "ability_event",
          channel: ch,
          origin: [Math.round(pos.x * 1000) / 1000, pos.y, Math.round(pos.z * 1000) / 1000],
          forward: [Math.round(Math.sin(yaw) * 1000) / 1000, 0.0, Math.round(Math.cos(yaw) * 1000) / 1000],
          display_name: String(abl.display_name || "Move"),
          radius_m: Math.round(radiusM * 100) / 100,
          magnitude_milli: magMilli,
        });
        if (isLocalInPvpMatch() && activePvpMatch) {
          const primName = String(firstNode.primitive || "Impulse");
          const pvpDmg = Math.max(12, Math.min(30, Math.round(14 + (magMilli / 500))));
          const pvpPoise = Math.max(12, Math.min(28, Math.round(14 + (radiusM * 2.5))));
          const opp = activePvpMatch.fighter_a && activePvpMatch.fighter_a.player_id === playerId
            ? activePvpMatch.fighter_b
            : activePvpMatch.fighter_a;
          sendWsJson({
            type: "pvp_attack_event",
            match_id: activePvpMatch.match_id,
            damage: pvpDmg,
            poise_damage: pvpPoise,
            channel: ch,
            ability_name: String(abl.display_name || "Move"),
            primitive: primName,
            origin: [Math.round(pos.x * 1000) / 1000, pos.y, Math.round(pos.z * 1000) / 1000],
            target_pos: opp && Array.isArray(opp.corner_pos) ? opp.corner_pos : [0, 0.05, 12],
          });
        }
        btnEl.classList.add("fired");
        setTimeout(() => btnEl.classList.remove("fired"), 220);
        const norm = worldPosToScreenNorm(pos.x, pos.z);
        spawnWorldBurst(norm.nx, norm.ny, "#F5C257");
        if (!isLocalInPvpMatch()) showToast(String(abl.display_name || "Move"), false);
      }

      function triggerEmote(kind, btnEl) {
        sendWsJson({ type: "emote_event", kind: kind });
        btnEl.classList.add("pulsed");
        setTimeout(() => btnEl.classList.remove("pulsed"), 260);
        emoteTray.classList.remove("open");
      }

      // --- Thumbstick & WASD / Click Locomotion ---
      function updateThumbstickFromClientXY(clientX, clientY) {
        const rect = thumbStage.getBoundingClientRect();
        const cx = rect.left + rect.width / 2;
        const cy = rect.top + rect.height / 2;
        const maxR = rect.width * 0.32;
        let dx = clientX - cx;
        let dy = clientY - cy;
        const dist = Math.hypot(dx, dy);
        if (dist > maxR && dist > 0) {
          dx = (dx / dist) * maxR;
          dy = (dy / dist) * maxR;
        }
        thumbKnob.style.transform = "translate3d(" + dx.toFixed(1) + "px, " + dy.toFixed(1) + "px, 0)";
        const nx = dx / maxR;
        const nz = dy / maxR;
        if (Math.hypot(nx, nz) < 0.14) {
          inputVec.x = 0; inputVec.z = 0;
        } else {
          inputVec.x = nx; inputVec.z = nz; clickTarget = null;
        }
      }

      function resetThumbstick() {
        activePointerId = null;
        inputVec.x = 0; inputVec.z = 0;
        thumbKnob.style.transform = "translate3d(0px, 0px, 0)";
      }

      thumbStage.addEventListener("pointerdown", (ev) => {
        ev.preventDefault();
        activePointerId = ev.pointerId;
        try { thumbStage.setPointerCapture(ev.pointerId); } catch (_) {}
        updateThumbstickFromClientXY(ev.clientX, ev.clientY);
      });
      thumbStage.addEventListener("pointermove", (ev) => {
        if (activePointerId === ev.pointerId) { ev.preventDefault(); updateThumbstickFromClientXY(ev.clientX, ev.clientY); }
      });
      thumbStage.addEventListener("pointerup", (ev) => { if (activePointerId === ev.pointerId) resetThumbstick(); });
      thumbStage.addEventListener("pointercancel", (ev) => { if (activePointerId === ev.pointerId) resetThumbstick(); });

      function getCombinedMoveVector() {
        const kx = (keyState.right ? 1 : 0) - (keyState.left ? 1 : 0);
        const kz = (keyState.down ? 1 : 0) - (keyState.up ? 1 : 0);
        if (kx !== 0 || kz !== 0) {
          clickTarget = null;
          const m = Math.hypot(kx, kz);
          return { x: kx / m, z: kz / m };
        }
        if (Math.hypot(inputVec.x, inputVec.z) > 0.05) {
          return { x: inputVec.x, z: inputVec.z };
        }
        if (clickTarget) {
          const dx = clickTarget.x - pos.x;
          const dz = clickTarget.z - pos.z;
          const d = Math.hypot(dx, dz);
          if (d < 0.5) { clickTarget = null; return { x: 0, z: 0 }; }
          return { x: dx / d, z: dz / d };
        }
        return { x: 0, z: 0 };
      }

      function startControlLoop() {
        if (loopTimer !== null) return;
        lastFrameMs = performance.now();
        loopTimer = setInterval(() => {
          const now = performance.now();
          const dt = Math.min(0.1, Math.max(0.01, (now - lastFrameMs) / 1000));
          lastFrameMs = now;

          const mv = getCombinedMoveVector();
          if (Math.hypot(mv.x, mv.z) > 0.05) {
            const vx = mv.x * MOVE_SPEED_MPS;
            const vz = mv.z * MOVE_SPEED_MPS;
            pos.x = Math.max(PLAZA_BOUNDS.minX, Math.min(PLAZA_BOUNDS.maxX, pos.x + vx * dt));
            pos.z = Math.max(PLAZA_BOUNDS.minZ, Math.min(PLAZA_BOUNDS.maxZ, pos.z + vz * dt));
            yaw = Math.atan2(vx, vz);
            if (wsConnected && (now - lastStateSentMs) >= STATE_INTERVAL_MS) {
              lastStateSentMs = now;
              sendLocomotionState(vx, vz, "Walk_Cycle");
            }
            wasMoving = true;
          } else if (wasMoving) {
            wasMoving = false;
            if (wsConnected) {
              lastStateSentMs = now;
              sendLocomotionState(0, 0, "Idle_Breath");
            }
          }
        }, 25);
      }

      // --- Live Golden-Hour Washington Square World Canvas ---
      function worldPosToScreenNorm(wx, wz) {
        const nx = 0.16 + ((wx - PLAZA_BOUNDS.minX) / (PLAZA_BOUNDS.maxX - PLAZA_BOUNDS.minX)) * 0.68;
        const ny = 0.56 + ((wz - PLAZA_BOUNDS.minZ) / (PLAZA_BOUNDS.maxZ - PLAZA_BOUNDS.minZ)) * 0.30;
        return { nx, ny };
      }

      function spawnWorldBurst(nx, ny, color) {
        bursts.push({ nx, ny, r: 10, a: 0.9, color });
      }

      function resizeOverlayCanvases() {
        const dpr = Math.min(2, window.devicePixelRatio || 1);
        for (const [cv, cx] of [[segCanvas, segCtx], [atlasCanvas, atlasCtx]]) {
          cv.width = Math.round(window.innerWidth * dpr);
          cv.height = Math.round(window.innerHeight * dpr);
          cx.setTransform(dpr, 0, 0, dpr, 0, 0);
        }
        const now = performance.now();
        renderSegmentationPreview(now);
        renderAtlasHalo(now);
      }

      function resizeWorldCanvas() {
        const dpr = Math.min(2, window.devicePixelRatio || 1);
        worldCanvas.width = Math.round(window.innerWidth * dpr);
        worldCanvas.height = Math.round(window.innerHeight * dpr);
        worldCtx.setTransform(dpr, 0, 0, dpr, 0, 0);
        resizeOverlayCanvases();
      }

      worldCanvas.addEventListener("click", (ev) => {
        if (activeScreen !== "play") return;
        const w = window.innerWidth;
        const h = window.innerHeight;
        const nx = Math.max(0.16, Math.min(0.84, ev.clientX / w));
        const ny = Math.max(0.56, Math.min(0.86, ev.clientY / h));
        clickTarget = {
          x: PLAZA_BOUNDS.minX + ((nx - 0.16) / 0.68) * (PLAZA_BOUNDS.maxX - PLAZA_BOUNDS.minX),
          z: PLAZA_BOUNDS.minZ + ((ny - 0.56) / 0.30) * (PLAZA_BOUNDS.maxZ - PLAZA_BOUNDS.minZ),
        };
        spawnWorldBurst(nx, ny, "#FAF8F5");
      });

      function renderWorldBackdrop(t) {
        const w = window.innerWidth;
        const h = window.innerHeight;
        const isRaid = Boolean(currentBoss && currentBoss.active);

        if (worldBgReady && WORLD_BG_IMG.naturalWidth > 0) {
          const iw = WORLD_BG_IMG.naturalWidth;
          const ih = WORLD_BG_IMG.naturalHeight;
          const zoom = 1.04 + Math.sin(t * 0.00022) * 0.014;
          const sc = Math.max(w / iw, h / ih) * zoom;
          const dw = iw * sc;
          const dh = ih * sc;
          const panX = Math.sin(t * 0.00016) * Math.min(24, (dw - w) * 0.25);
          const dx = (w - dw) * 0.5 + panX;
          const dy = (h - dh) * 0.5;
          worldCtx.drawImage(WORLD_BG_IMG, dx, dy, dw, dh);

          if (isRaid) {
            const raidTint = worldCtx.createLinearGradient(0, 0, 0, h);
            raidTint.addColorStop(0, "rgba(22, 12, 34, 0.58)");
            raidTint.addColorStop(0.55, "rgba(68, 22, 38, 0.34)");
            raidTint.addColorStop(1, "rgba(10, 10, 16, 0.72)");
            worldCtx.fillStyle = raidTint;
            worldCtx.fillRect(0, 0, w, h);
          }
        } else {
          const fallbackSky = worldCtx.createLinearGradient(0, 0, 0, h);
          fallbackSky.addColorStop(0, "#2B221D");
          fallbackSky.addColorStop(0.5, "#5A4032");
          fallbackSky.addColorStop(1, "#0B0C10");
          worldCtx.fillStyle = fallbackSky;
          worldCtx.fillRect(0, 0, w, h);
        }

        // Kaiju Resonance Pulse when Raid is Active
        if (isRaid) {
          const fx = w * 0.5;
          const fy = h * 0.62;
          const pulse = 28 + ((t * 0.04) % 96);
          worldCtx.beginPath();
          worldCtx.ellipse(fx, fy, pulse * 1.65, pulse * 0.44, 0, 0, Math.PI * 2);
          worldCtx.strokeStyle = "rgba(255, 86, 48, " + (0.76 * (1 - (pulse - 28) / 96)).toFixed(2) + ")";
          worldCtx.lineWidth = 2;
          worldCtx.stroke();
        }

        // Gentle Ambient Floating Golden-Hour Sun Motes
        for (let i = 0; i < 16; i += 1) {
          const mx = ((Math.sin(i * 1.9 + t * 0.00022) * 0.5 + 0.5) * w);
          const my = ((Math.cos(i * 2.3 + t * 0.00028) * 0.5 + 0.5) * h * 0.78);
          worldCtx.fillStyle = isRaid ? "rgba(255, 136, 98, 0.28)" : "rgba(255, 236, 198, 0.26)";
          worldCtx.beginPath();
          worldCtx.arc(mx, my, 1.4 + (i % 2) * 0.8, 0, Math.PI * 2);
          worldCtx.fill();
        }

        // Bursts & Live Player / Peer Beacons in Play Mode
        if (activeScreen === "play") {
          for (let i = bursts.length - 1; i >= 0; i -= 1) {
            const b = bursts[i];
            b.r += 2.8; b.a *= 0.91;
            worldCtx.beginPath();
            worldCtx.ellipse(b.nx * w, b.ny * h, b.r * 1.25, b.r * 0.5, 0, 0, Math.PI * 2);
            worldCtx.strokeStyle = b.color;
            worldCtx.globalAlpha = Math.max(0, b.a);
            worldCtx.lineWidth = 2;
            worldCtx.stroke();
            worldCtx.globalAlpha = 1;
            if (b.a < 0.04) bursts.splice(i, 1);
          }

          // Peers
          for (const peer of peersMap.values()) {
            const px = Array.isArray(peer.pos) ? Number(peer.pos[0] || 0) : 0;
            const pz = Array.isArray(peer.pos) ? Number(peer.pos[2] || -10) : -10;
            const pn = worldPosToScreenNorm(px, pz);
            worldCtx.beginPath();
            worldCtx.arc(pn.nx * w, pn.ny * h, 6, 0, Math.PI * 2);
            worldCtx.fillStyle = "#F5C257";
            worldCtx.fill();
            worldCtx.fillStyle = "rgba(255, 255, 255, 0.78)";
            worldCtx.font = '600 11px -apple-system, sans-serif';
            worldCtx.textAlign = "center";
            worldCtx.fillText(String(peer.player_name || "Scout"), pn.nx * w, pn.ny * h - 12);
          }

          // You + your Scanmon ground halo
          const meN = worldPosToScreenNorm(pos.x, pos.z);
          const ux = meN.nx * w;
          const uy = meN.ny * h;
          worldCtx.beginPath();
          worldCtx.ellipse(ux, uy + 10, 22, 8, 0, 0, Math.PI * 2);
          worldCtx.strokeStyle = "rgba(52, 211, 153, 0.85)";
          worldCtx.lineWidth = 2;
          worldCtx.stroke();

          worldCtx.beginPath();
          worldCtx.arc(ux, uy - 6, 13, 0, Math.PI * 2);
          worldCtx.fillStyle = currentSwatches[0] || "#D9744A";
          worldCtx.fill();
          worldCtx.lineWidth = 2;
          worldCtx.strokeStyle = "#FAF8F5";
          worldCtx.stroke();
        }

        renderSegmentationPreview(t);
        renderAtlasHalo(t);
        requestAnimationFrame(renderWorldBackdrop);
      }

      // Interactive 3D-Tilt on Specimen Reveal Card
      holoCard.addEventListener("pointermove", (ev) => {
        const r = holoCard.getBoundingClientRect();
        const nx = (ev.clientX - r.left) / Math.max(1, r.width);
        const ny = (ev.clientY - r.top) / Math.max(1, r.height);
        holoCard.style.transform = "rotateX(" + ((0.5 - ny) * 18).toFixed(1) + "deg) rotateY(" + ((nx - 0.5) * 20).toFixed(1) + "deg)";
        holoSheen.style.background = "radial-gradient(circle at " + (nx * 100).toFixed(0) + "% " + (ny * 100).toFixed(0) + "%, rgba(255,255,255,0.45) 0%, rgba(255,255,255,0) 56%)";
      });
      holoCard.addEventListener("pointerleave", () => {
        holoCard.style.transform = "rotateX(0deg) rotateY(0deg)";
      });

      // Keyboard Steering
      window.addEventListener("keydown", (ev) => {
        if (ev.target && (ev.target.tagName === "INPUT" || ev.target.tagName === "TEXTAREA")) return;
        if (ev.key === "w" || ev.key === "W" || ev.key === "ArrowUp") keyState.up = true;
        if (ev.key === "s" || ev.key === "S" || ev.key === "ArrowDown") keyState.down = true;
        if (ev.key === "a" || ev.key === "A" || ev.key === "ArrowLeft") keyState.left = true;
        if (ev.key === "d" || ev.key === "D" || ev.key === "ArrowRight") keyState.right = true;
        if (ev.key === " " && activeScreen === "play") {
          if (isLocalInPvpMatch() && currentBlueprint && Array.isArray(currentBlueprint.abilities) && currentBlueprint.abilities[0]) {
            ev.preventDefault();
            const pBtn = abilityPadGrid.querySelector(".orb-primary");
            triggerCompiledAbility(currentBlueprint.abilities[0], pBtn || abilityPadGrid);
          } else if (currentBoss && currentBoss.active) {
            ev.preventDefault();
            sendBossStrikePulse(null);
          }
        }
      });
      window.addEventListener("keyup", (ev) => {
        if (ev.key === "w" || ev.key === "W" || ev.key === "ArrowUp") keyState.up = false;
        if (ev.key === "s" || ev.key === "S" || ev.key === "ArrowDown") keyState.down = false;
        if (ev.key === "a" || ev.key === "A" || ev.key === "ArrowLeft") keyState.left = false;
        if (ev.key === "d" || ev.key === "D" || ev.key === "ArrowRight") keyState.right = false;
      });
      window.addEventListener("resize", resizeWorldCanvas);

      // Wire Navigation & Actions
      btnOpenCamera.addEventListener("click", () => showScreen("camera"));
      btnCamBack.addEventListener("click", () => showScreen("intro"));
      btnRevealAgain.addEventListener("click", () => showScreen("camera"));
      btnRescan.addEventListener("click", () => showScreen("camera"));
      btnEnterWorld.addEventListener("click", () => {
        showScreen("play");
        connectOrSyncRoom();
      });
      btnBackToController.addEventListener("click", () => {
        if (currentBlueprint) showScreen("play");
      });

      btnSnapCamera.addEventListener("click", () => {
        if (mediaStream && !liveVideo.classList.contains("hidden") && liveVideo.videoWidth > 0) {
          try {
            prepareLiveVideoForSegReview();
          } catch (err) {
            showToast(err instanceof Error ? err.message : "Capture failed", true);
          }
          return;
        }
        cameraInput.value = "";
        cameraInput.click();
      });

      camFallbackStage.addEventListener("click", () => {
        cameraInput.value = "";
        cameraInput.click();
      });

      cameraInput.addEventListener("change", async () => {
        const file = cameraInput.files && cameraInput.files[0];
        if (!file) return;
        try {
          await preparePhotoFileForSegReview(file);
        } catch (err) {
          showToast(err instanceof Error ? err.message : "Could not process photo.", true);
        }
      });

      segCanvas.addEventListener("click", (ev) => {
        if (!segReviewOpen || segThinkingActive) return;
        const w = window.innerWidth;
        const h = window.innerHeight;
        const sc = Math.max(w / 784, h / 784);
        const dw = 784 * sc;
        const dh = 784 * sc;
        const dx = (w - dw) * 0.5;
        const dy = (h - dh) * 0.5;
        const nx = Math.max(0.08, Math.min(0.92, (ev.clientX - dx) / dw));
        const ny = Math.max(0.08, Math.min(0.92, (ev.clientY - dy) / dh));
        segSeedNorm = { x: nx, y: ny };
        segMaskData = computeForegroundSegmentation(rawCaptureCanvas, nx, ny);
        segHintEl.textContent = "Selection updated · Tap photo to adjust";
      });

      btnSegRetake.addEventListener("click", () => closeSegReview(true));

      btnSegConfirm.addEventListener("click", async () => {
        if (!segReviewOpen || segThinkingActive) return;
        try {
          applySegmentationMaskToNeutralMatte();
          const blob = await canvasToSanitizedBlob(previewCanvas);
          const ext = blob.type === "image/webp" ? "webp" : "jpg";
          await uploadSanitizedBlob(blob, segPendingFilename.replace(/\.\w+$/, "." + ext));
        } catch (err) {
          setThinkingState(false);
          segConfirmDock.classList.add("open");
          showToast(err instanceof Error ? err.message : "Could not send object.", true);
        }
      });

      async function runDemoHatch() {
        try {
          await synthesizeDemoSpecimenBlob();
          openSegReview("demo_specimen.webp");
        } catch (err) {
          showToast(err instanceof Error ? err.message : "Could not hatch sample.", true);
        }
      }

      btnDemoHatch.addEventListener("click", runDemoHatch);
      btnIntroDemo.addEventListener("click", () => {
        showScreen("camera");
        runDemoHatch();
      });

      btnSummonRaid.addEventListener("click", sendBossSpawnRequest);
      btnCoopStrike.addEventListener("click", () => sendBossStrikePulse(null));
      btnQuickDuel.addEventListener("click", () => {
        const peerList = Array.from(peersMap.values());
        if (peerList.length === 1) {
          sendPvpChallenge(peerList[0].player_id, peerList[0].player_name || peerList[0].player_id);
        } else {
          openRoomSheet(false);
        }
      });
      btnPvpAccept.addEventListener("click", () => {
        if (!incomingPvpChallenge) return;
        sendWsJson({
          type: "pvp_challenge_respond",
          challenge_id: incomingPvpChallenge.challenge_id,
          accept: true,
        });
        renderIncomingPvpChallenge(null);
      });
      btnPvpDecline.addEventListener("click", () => {
        if (!incomingPvpChallenge) return;
        sendWsJson({
          type: "pvp_challenge_respond",
          challenge_id: incomingPvpChallenge.challenge_id,
          accept: false,
        });
        renderIncomingPvpChallenge(null);
      });
      btnPvpForfeit.addEventListener("click", () => {
        if (!activePvpMatch) return;
        sendWsJson({ type: "pvp_forfeit", match_id: activePvpMatch.match_id });
      });

      btnEmoteToggle.addEventListener("click", () => emoteTray.classList.toggle("open"));
      document.querySelectorAll(".emote-btn").forEach((btn) => {
        btn.addEventListener("click", () => triggerEmote(btn.dataset.emote || "wave", btn));
      });

      for (const id of ["intro-room-btn", "cam-room-btn", "play-room-btn"]) {
        document.getElementById(id).addEventListener("click", () => openRoomSheet(false));
      }
      btnSheetClose.addEventListener("click", closeRoomSheet);
      btnSheetSave.addEventListener("click", () => {
        try { sessionStorage.setItem("scanmon_player_name", getCleanPlayerName()); } catch (_) {}
        activeRoomCode = getCleanRoomCode();
        syncRoomLabels();
        closeRoomSheet();
        if (currentBlueprint) connectOrSyncRoom();
        probePartyInfo();
      });

      roomCodeInput.addEventListener("input", () => {
        roomCodeInput.value = roomCodeInput.value.toUpperCase().replace(/[^A-Z0-9]/g, "").slice(0, 4);
      });

      async function probePartyInfo() {
        if (LAN_AUTH_REQUIRED && !getLanToken()) return;
        try {
          const headers = {};
          const tok = getLanToken();
          if (tok) headers["Authorization"] = "Bearer " + tok;
          const res = await fetch("/v1/party/info", { headers });
          if (!res.ok) return;
          const info = await res.json();
          if (Array.isArray(info.active_rooms)) {
            const match = info.active_rooms.find((r) => r.room_code === getCleanRoomCode());
            if (match && typeof match.player_count === "number") {
              roomPlayerCount = Math.max(1, match.player_count);
              syncRoomLabels();
            }
          }
        } catch (_) {}
      }

      // Initialize
      extractAndStripHashToken();
      if (ROOM_FALLBACK) showToast("Switched to room " + DEFAULT_ROOM, false);
      try {
        const savedName = sessionStorage.getItem("scanmon_player_name");
        playerNameInput.value = savedName || ("SCOUT-" + playerId.slice(-4).toUpperCase());
      } catch (_) {
        playerNameInput.value = "SCOUT-" + playerId.slice(-4).toUpperCase();
      }
      if (LAN_AUTH_REQUIRED && !getLanToken()) {
        openRoomSheet(true);
      }
      syncRoomLabels();
      updatePeerCounterUI();
      buildRadialAbilityArc([]);
      resizeWorldCanvas();
      probePartyInfo();
      requestAnimationFrame(renderWorldBackdrop);
    })();
