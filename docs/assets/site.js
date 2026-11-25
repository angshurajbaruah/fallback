/* Fallback · site behaviour
   Theme, cursor-reactive bloom, pointer parallax, reveals, accordion, copy, pause. */
(function () {
  'use strict';
  var reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  var fine = window.matchMedia('(pointer: fine)').matches;

  /* ---------- theme ---------- */
  function store(k, v) { try { localStorage.setItem(k, v); } catch (e) {} }
  function load(k) { try { return localStorage.getItem(k); } catch (e) { return null; } }

  function setTheme(t) {
    document.documentElement.setAttribute('data-theme', t);
    var m = document.querySelector('meta[name="theme-color"]');
    if (m) m.setAttribute('content', t === 'dark' ? '#000000' : '#f7f5f6');
  }
  var saved = load('fb-theme');
  setTheme(saved || (window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light'));

  window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', function (e) {
    if (!load('fb-theme')) setTheme(e.matches ? 'dark' : 'light');
  });

  document.addEventListener('click', function (e) {
    var b = e.target.closest('.tsw');
    if (!b) return;
    var next = document.documentElement.getAttribute('data-theme') === 'dark' ? 'light' : 'dark';
    setTheme(next);
    store('fb-theme', next);
  });

  /* ---------- sticky header ---------- */
  var hdr = document.querySelector('.hdr');
  if (hdr) {
    var onScroll = function () { hdr.classList.toggle('stuck', window.scrollY > 40); };
    onScroll();
    window.addEventListener('scroll', onScroll, { passive: true });
  }

  /* ---------- the cyan bloom follows the cursor, folders drift with it ----------
     One rAF loop. Bloom position eases toward the pointer; each file card drifts
     toward it by a depth-scaled fraction, so the light and the paper move together. */
  var hero = document.querySelector('.hero');
  var bloom = hero && hero.querySelector('.bloom');
  var bloom2 = hero && hero.querySelector('.bloom2');
  var objs = hero ? [].slice.call(hero.querySelectorAll('.fobj')) : [];

  if (hero && bloom && !reduce) {
    var tx = 50, ty = 52;          // target, in %
    var cx = 50, cy = 52;          // current bloom
    var c2x = 46, c2y = 58;        // current trailing bloom
    var px = 0, py = 0;            // pointer offset from centre, -0.5..0.5
    var qx = 0, qy = 0;            // eased pointer offset for the cards
    var live = false, idle = 0, raf = null;

    var tick = function () {
      // drift gently on its own when nobody is pointing
      if (!live) {
        idle += 0.0045;
        tx = 50 + Math.cos(idle) * 9;
        ty = 52 + Math.sin(idle * 0.8) * 7;
        px += (Math.cos(idle) * 0.12 - px) * 0.02;
        py += (Math.sin(idle * 0.8) * 0.1 - py) * 0.02;
      }
      cx += (tx - cx) * 0.065;
      cy += (ty - cy) * 0.065;
      c2x += (tx - c2x) * 0.028;   // the second bloom lags, so the light has depth
      c2y += (ty - c2y) * 0.028;
      qx += (px - qx) * 0.06;
      qy += (py - qy) * 0.06;

      bloom.style.setProperty('--mx', cx.toFixed(2) + '%');
      bloom.style.setProperty('--my', cy.toFixed(2) + '%');
      if (bloom2) {
        bloom2.style.setProperty('--mx2', c2x.toFixed(2) + '%');
        bloom2.style.setProperty('--my2', c2y.toFixed(2) + '%');
      }
      for (var i = 0; i < objs.length; i++) {
        var d = parseFloat(objs[i].dataset.depth || 1);
        // travel is kept small so a card can never drift out of its gutter into the copy
        objs[i].style.transform =
          'translate3d(' + (qx * d * 15).toFixed(1) + 'px,' + (qy * d * 12).toFixed(1) + 'px,0)';
      }
      raf = requestAnimationFrame(tick);
    };

    if (fine) {
      hero.addEventListener('pointermove', function (ev) {
        var r = hero.getBoundingClientRect();
        tx = ((ev.clientX - r.left) / r.width) * 100;
        ty = ((ev.clientY - r.top) / r.height) * 100;
        px = (ev.clientX - r.left) / r.width - 0.5;
        py = (ev.clientY - r.top) / r.height - 0.5;
        live = true;
      }, { passive: true });
      hero.addEventListener('pointerleave', function () { live = false; });
    }

    // only run while the hero is on screen
    var heroIO = new IntersectionObserver(function (es) {
      es.forEach(function (e) {
        if (e.isIntersecting && !raf) { raf = requestAnimationFrame(tick); }
        else if (!e.isIntersecting && raf) { cancelAnimationFrame(raf); raf = null; }
      });
    }, { threshold: 0 });
    heroIO.observe(hero);

    objs.forEach(function (o) {
      o.addEventListener('pointerenter', function () { o.style.zIndex = 4; });
      o.addEventListener('pointerleave', function () { o.style.zIndex = ''; });
    });
  }

  /* ---------- headline on load ---------- */
  requestAnimationFrame(function () {
    document.querySelectorAll('[data-go]').forEach(function (el) { el.classList.add('go'); });
  });

  /* ---------- reveal once (fallback for browsers without scroll timelines) ---------- */
  var needsIO = !(CSS && CSS.supports && CSS.supports('animation-timeline', 'view()'));
  var revealIO = new IntersectionObserver(function (es) {
    es.forEach(function (e) {
      if (!e.isIntersecting) return;
      var el = e.target;
      var kids = el.querySelectorAll('.rv');
      if (kids.length) {
        kids.forEach(function (k, i) {
          k.style.animationDelay = Math.min(i * 60, 300) + 'ms';
          k.classList.add('in');
        });
      }
      if (el.classList.contains('rv')) el.classList.add('in');
      if (el.classList.contains('term')) el.classList.add('in');
      revealIO.unobserve(el);
    });
    // triggers as the element starts entering rather than once it is well inside,
    // so things ease up into place instead of popping in after you have seen the gap
  }, { threshold: 0.01, rootMargin: '0px 0px -4% 0px' });

  document.querySelectorAll('[data-rv],.term,.rv').forEach(function (el) { revealIO.observe(el); });

  if (needsIO) {
    // rows and rails that would have used a scroll timeline
    var rowIO = new IntersectionObserver(function (es) {
      es.forEach(function (e) {
        if (e.isIntersecting) { e.target.style.animation = 'rise 560ms cubic-bezier(.05,.7,.1,1) both'; rowIO.unobserve(e.target); }
      });
    }, { threshold: 0.2 });
    document.querySelectorAll('.wtab tr').forEach(function (r) {
      r.style.animation = 'none'; r.style.opacity = '0'; rowIO.observe(r);
    });
    document.querySelectorAll('.rail').forEach(function (r) { r.classList.add('norail'); });
  }

  /* ---------- FAQ ---------- */
  document.querySelectorAll('.q .qs').forEach(function (s) {
    s.setAttribute('aria-expanded', 'false');
    s.addEventListener('click', function () {
      var q = s.parentElement;
      var open = q.dataset.open === '1';
      q.dataset.open = open ? '0' : '1';
      s.setAttribute('aria-expanded', String(!open));
    });
  });

  /* ---------- copy buttons ---------- */
  document.querySelectorAll('[data-copy]').forEach(function (b) {
    b.addEventListener('click', function () {
      var text = b.getAttribute('data-copy');
      var done = function () {
        b.classList.add('done');
        b.setAttribute('aria-label', 'Copied');
        setTimeout(function () { b.classList.remove('done'); b.setAttribute('aria-label', 'Copy command'); }, 2000);
      };
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(text).then(done, function () {});
      } else {
        var ta = document.createElement('textarea');
        ta.value = text; document.body.appendChild(ta); ta.select();
        try { document.execCommand('copy'); done(); } catch (e) {}
        document.body.removeChild(ta);
      }
    });
  });

  /* ---------- pause the looping demo ---------- */
  document.querySelectorAll('.pz').forEach(function (b) {
    b.addEventListener('click', function () {
      var d = document.querySelector('.demo');
      if (!d) return;
      var paused = d.classList.toggle('paused');
      b.setAttribute('aria-label', paused ? 'Play animation' : 'Pause animation');
    });
  });

  /* ---------- the looping film ----------
     Autoplays muted on a loop. If the visitor asks for reduced motion it stays on the
     poster with controls instead, and it pauses whenever it scrolls out of view. */
  var film = document.getElementById('film-video');
  if (film) {
    var state = document.getElementById('film-state');
    if (reduce) {
      film.removeAttribute('autoplay');
      film.loop = false;
      film.controls = true;
      film.pause();
      if (state) state.textContent = 'Press play to watch';
    } else {
      var frame = film.closest('.vframe');
      var sndBtn = document.getElementById('film-sound-btn');
      var sndLbl = document.getElementById('film-sound-label');

      var say = function () {
        if (!state) return;
        state.textContent = film.paused ? 'Paused'
          : (film.muted ? 'Playing on a loop, sound off' : 'Playing with sound');
      };

      // Autoplay is only allowed while muted, so sound is a deliberate click.
      if (sndBtn) {
        sndBtn.addEventListener('click', function (ev) {
          ev.stopPropagation();
          film.muted = !film.muted;
          if (!film.muted) { film.volume = 1; var p = film.play(); if (p && p.catch) p.catch(function () {}); }
          if (frame) frame.classList.toggle('sound', !film.muted);
          if (sndLbl) sndLbl.textContent = film.muted ? 'Sound on' : 'Sound off';
          sndBtn.setAttribute('aria-label', film.muted ? 'Turn the sound on' : 'Turn the sound off');
          say();
        });
      }

      film.addEventListener('click', function () {
        if (film.paused) { film.play(); } else { film.pause(); }
        say();
      });
      film.style.cursor = 'pointer';
      // pause when it scrolls away; muting too, so sound never follows you down the page
      var filmIO = new IntersectionObserver(function (es) {
        es.forEach(function (e) {
          if (e.isIntersecting) { var p = film.play(); if (p && p.catch) p.catch(function () {}); }
          else {
            film.pause();
            if (!film.muted) {
              film.muted = true;
              if (frame) frame.classList.remove('sound');
              if (sndLbl) sndLbl.textContent = 'Sound on';
            }
          }
          say();
        });
      }, { threshold: 0.15 });
      filmIO.observe(film);
    }
  }

  /* ---------- year ---------- */
  document.querySelectorAll('[data-year]').forEach(function (e) {
    e.textContent = new Date().getFullYear();
  });
})();
