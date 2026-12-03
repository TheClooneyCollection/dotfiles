# Vendored browser assets

These files ship with the skill; no runtime downloads. Source files are unmodified upstream distributions. Refresh deliberately, then rerun the preview tests and browser smoke checks.

| Library | Pinned version | License | Upstream |
| --- | --- | --- | --- |
| Marked | 15.0.12 | MIT, see `marked.LICENSE` | https://github.com/markedjs/marked |
| DOMPurify | 3.5.1 | Apache-2.0 (redistribution choice), see `dompurify.LICENSE` | https://github.com/cure53/DOMPurify |
| github-markdown-css | 5.8.1 | MIT, see `github-markdown-css.LICENSE` | https://github.com/sindresorhus/github-markdown-css |
| github-highlight.css | 11.11.1 | BSD-3-Clause, see `highlight.LICENSE` | highlight.js npm package, `styles/github.css` via jsDelivr |
| highlight.js | 11.11.1 | BSD-3-Clause, see `highlight.LICENSE` | https://github.com/highlightjs/highlight.js |

Marked, DOMPurify and the CSS/license files came from the exact npm versions via jsDelivr. The highlight.js browser bundle came from cdnjs 11.11.1 (common languages). These upstream URLs are provenance only, never loaded by the preview.

DOMPurify is redistributed under Apache-2.0; its upstream license file also describes the alternative MPL-2.0 grant.

## SHA-256

```
cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30  dompurify.LICENSE
4164771f545d87f697360d9b1fa176ce8759a9acf83f1c47212aa1c2d2e0d619  github-highlight.css
5c932d88256b4ab958f64a856fa48e8bd1f55bc1d96b8149c65689e0c61789d3  github-markdown-css.LICENSE
a147b7b29753ef78c807d3b7921de2eb9f9165c59b16db3848236a5599f50f1b  github-markdown-dark.css
a1a198514565120cb1660fcb4583e3eaa00d84294ef8cf989d6c6aa7ffc0e1c0  github-markdown-light.css
6c081431591d9df696c82dc598fe1423765b8a299b200ed00b281afd0f64c490  highlight.LICENSE
c4a399dd6f488bc97a3546e3476747b3e714c99c57b9473154c6fb8d259b9381  highlight.min.js
8e3a3f82f59a60958f56ca08f445647c32a4733dc7ca6c2c46f6eb898471ab9c  marked.LICENSE
3e7e7d7feb3e5d58cb6c804f68ab5c24cc7e5eb6270fd6e5cbb9124739217d0c  marked.min.js
a13be6d8a4a810f42894a3112b219d642e403146100afee22d923a0ae9476d64  purify.min.js
```
