/* All rendering and assets stay on the preview server. */
const $ = selector => document.querySelector(selector);
const status = text => { $('#status').textContent = text; };
async function api(path, args = {}) {
  const response = await fetch(path + '?' + new URLSearchParams(args), {cache: 'no-store'});
  if (!response.ok) throw new Error('File unavailable. Check the input and refresh.');
  return response.json();
}
let catalog;
let panels = [];
function theme(dark) {
  document.documentElement.dataset.theme = dark ? 'dark' : 'light';
  $('#markdown-theme').href = '/assets/vendor/github-markdown-' + (dark ? 'dark' : 'light') + '.css';
  $('#theme').textContent = dark ? 'Light mode' : 'Dark mode';
  try { localStorage.setItem('docs-preview-theme', dark ? 'dark' : 'light'); } catch (_) {}
}
$('#theme').onclick = () => theme(document.documentElement.dataset.theme !== 'dark');
try { theme((localStorage.getItem('docs-preview-theme') || (matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light')) === 'dark'); } catch (_) {}
function slug(text) { return text.toLowerCase().replace(/[^\p{L}\p{N}\p{M}_\-\s]/gu, '').replace(/\s/g, '-'); }
function jump(panel, anchor) {
  const target = [...panel.article.querySelectorAll('[data-anchor]')].find(el => el.dataset.anchor === anchor);
  if (target) {
    if (catalog.mode === 'versions') target.scrollIntoView({block:'start'});
    else panel.scroll.scrollTop = target.offsetTop - panel.article.offsetTop;
  }
}
function buildTree(parent, nodes) {
  for (const node of nodes) {
    if (node.children) {
      const folder = document.createElement('details');
      const summary = document.createElement('summary');
      summary.textContent = node.name;
      folder.append(summary);
      buildTree(folder, node.children);
      parent.append(folder);
    } else {
      const button = document.createElement('button');
      button.textContent = node.name;
      button.dataset.id = node.id;
      button.onclick = () => render(panels[0], node.id);
      parent.append(button);
    }
  }
}
function revealFile(id) {
  $('nav [aria-current]')?.removeAttribute('aria-current');
  const button = $('nav button[data-id="' + id + '"]');
  button.setAttribute('aria-current', 'true');
  for (let folder = button.parentElement; folder.tagName === 'DETAILS'; folder = folder.parentElement) {
    folder.open = true;
  }
  button.scrollIntoView({block:'nearest', inline:'nearest'});
}
async function render(panel, id, anchor = '') {
  const generation = ++panel.generation;
  const doc = catalog.docs.find(item => item.id === id);
  if (!doc) return;
  try {
    const data = await api('/api/doc', {id});
    const fragment = DOMPurify.sanitize(marked.parse(data.text, {gfm:true}), {
      RETURN_DOM_FRAGMENT:true, SANITIZE_NAMED_PROPS:true, USE_PROFILES:{html:true},
      FORBID_TAGS:['area','map','style','form','video','audio','source','iframe','object','embed','link','meta'],
      FORBID_ATTR:['style','srcset','poster','background','ping','autofocus']
    });
    // Strip image sources before inserting anything into the live document.
    const images = [...fragment.querySelectorAll('img')].map(img => {
      const href = img.getAttribute('src') || ''; img.removeAttribute('src'); return {img,href};
    });
    const links = [...fragment.querySelectorAll('a')].map(a => {
      const href = a.getAttribute('href') || ''; a.removeAttribute('href'); return {a,href};
    });
    const resolutions = new Map();
    const resolve = href => {
      if (!resolutions.has(href)) resolutions.set(href, api('/api/resolve', {id,href}));
      return resolutions.get(href);
    };
    await Promise.all(images.map(async ({img,href}) => {
      const resolved = await resolve(href);
      if (resolved.kind === 'image') img.src = '/image?' + new URLSearchParams({id,href});
      else { const note = document.createElement('span'); note.className='blocked'; note.textContent='[Image unavailable offline: ' + (img.alt || href) + ']'; img.replaceWith(note); }
    }));
    await Promise.all(links.map(async ({a,href}) => {
      const resolved = await resolve(href);
      if (resolved.kind === 'document') {
        a.href = '#' + encodeURIComponent(resolved.anchor);
        a.onclick = event => {
          event.preventDefault();
          if (catalog.mode === 'versions') {
            const target = panels.find(item => item.id === resolved.id);
            if (target) {
              if (resolved.anchor) jump(target, resolved.anchor);
              else target.container.scrollIntoView({block:'start'});
            }
          } else render(panel, resolved.id, resolved.anchor);
        };
      } else {a.setAttribute('aria-disabled','true'); a.title = 'Outside the selected documents: ' + href;}
    }));
    if (generation !== panel.generation) return;
    panel.id = id;
    panel.article.replaceChildren(fragment);
    const seen = new Set();
    panel.article.querySelectorAll('h1,h2,h3,h4,h5,h6').forEach(heading => {
      const base = slug(heading.textContent); let name = base; let suffix = 0;
      while(seen.has(name)) name = base + '-' + ++suffix;
      seen.add(name); heading.id = panel.key + '-' + name; heading.dataset.anchor = name;
      const link = document.createElement('a'); link.className='heading-link'; link.href='#'+encodeURIComponent(name);
      link.onclick = event => {event.preventDefault(); jump(panel,name);};
      link.append(...heading.childNodes); heading.append(link);
    });
    panel.article.querySelectorAll('pre code').forEach(code => hljs.highlightElement(code));
    if (panel.select) panel.select.value = id;
    if (panel.scroll) panel.scroll.scrollTop = 0;
    if (anchor) jump(panel, anchor);
    if (catalog.mode === 'files') {
      revealFile(id);
      history.replaceState(null,'', '#doc=' + id + (anchor ? '&anchor=' + encodeURIComponent(anchor) : ''));
    }
    status('Read from disk on refresh · External links and images stay offline');
  } catch (error) { if(generation === panel.generation) {panel.article.textContent = error.message; status(error.message);} }
}
function makePanel(index) {
  const container = document.createElement('section'); container.className='panel';
  const bar = document.createElement('div'); bar.className='panel-bar';
  const article = document.createElement('article'); article.className='markdown-body';
  const panel = {key:'panel'+index, id:null, generation:0,container,article,select:null,scroll:null};
  if (catalog.mode === 'versions') {
    const label = document.createElement('strong'); label.className='version-label';
    label.id = panel.key + '-label'; label.textContent = catalog.docs[index].label;
    container.setAttribute('aria-labelledby', label.id);
    bar.append(label); container.append(bar,article);
  } else {
    const select = document.createElement('select'); select.setAttribute('aria-label','Document');
    catalog.docs.forEach(doc => {const option=document.createElement('option'); option.value=doc.id; option.textContent=doc.label; select.append(option);});
    bar.append(select);
    const scroll = document.createElement('div'); scroll.className='scroll'; scroll.append(article);
    container.append(bar,scroll);
    panel.select = select; panel.scroll = scroll;
    select.onchange = () => render(panel,select.value);
  }
  $('#panels').append(container);
  return panel;
}
(async () => {
  try {
    catalog = await api('/api/catalog');
    $('#mode').textContent = catalog.mode === 'files' ? 'Files' : 'Versions';
    document.body.classList.toggle('versions',catalog.mode==='versions');
    panels = Array.from({length:catalog.mode==='versions'?catalog.docs.length:1},(_,i)=>makePanel(i));
    if (catalog.mode === 'files') buildTree($('nav'), catalog.tree);
    const hash = new URLSearchParams(location.hash.slice(1));
    await Promise.all(panels.map((panel,i)=>render(panel, (catalog.mode === 'files' && i===0 && catalog.docs.some(d=>d.id===hash.get('doc'))) ? hash.get('doc') : catalog.docs[i].id, i===0 ? hash.get('anchor') || '' : '')));
  } catch(error) {status(error.message);}
})();
