# Third-Party Notices

Rork Highlighter includes or depends on the permissively licensed software
listed below. Each component remains under its original license.

## Oniguruma

Rork Highlighter includes the sources of Oniguruma 6.9.10 from
https://github.com/kkos/oniguruma, copied from the release archive
`onig-6.9.10.tar.gz` with SHA-256
`2a5cfc5ae259e4e97f86b68dfffc152cdaffe94e2060b770cb827238d769fc05`.
`Oniguruma.lock.json` records the digest of every copied file, and
`Sources/COniguruma/COPYING` retains the upstream license file. Oniguruma is
licensed under BSD-2-Clause.

Copyright (c) 2002-2021  K.Kosako  <kkosako0@gmail.com>
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions
are met:
1. Redistributions of source code must retain the above copyright
   notice, this list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright
   notice, this list of conditions and the following disclaimer in the
   documentation and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE AUTHOR AND CONTRIBUTORS ``AS IS'' AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
ARE DISCLAIMED.  IN NO EVENT SHALL THE AUTHOR OR CONTRIBUTORS BE LIABLE
FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS
OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT
LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY
OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF
SUCH DAMAGE.

<!-- textmate-grammars:start -->

## TextMate grammars

Rork Highlighter bundles TextMate grammars from tm-grammars 1.32.22
(https://github.com/shikijs/textmate-grammars-themes), which collects them as
JSON for Shiki. tm-grammars is licensed under MIT, Copyright (c) 2021 Pine Wu
and Copyright (c) 2023 Anthony Fu, and its license is retained in
`ThirdPartyLicenses/TextMate/tm-grammars.txt`.

`Sources/RorkHighlighter/Resources/TextMate/Grammars.pack` stores each grammar
unchanged and compressed, and `TextMateGrammars.lock.json` records the SHA-256
digest of every grammar. Each grammar remains under its own license.

| Grammar | Upstream source | License | Retained license |
| --- | --- | --- | --- |
| `astro` | https://github.com/withastro/language-tools/blob/8e55c37cbcf134dedf0068781245da5a9d46d081/packages/vscode/syntaxes/astro.tmLanguage.src.yaml | MIT | `ThirdPartyLicenses/TextMate/astro.txt` |
| `c` | https://github.com/microsoft/vscode/blob/bd1abe08c38bb5deccf65610f8f3c03d2338d20d/extensions/cpp/syntaxes/c.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/c.txt` |
| `cpp` | https://github.com/microsoft/vscode/blob/8623a79836fba2e7e058e3493345ee068d28ce4f/extensions/cpp/syntaxes/cpp.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/cpp.txt` |
| `cpp-macro` | https://github.com/microsoft/vscode/blob/8623a79836fba2e7e058e3493345ee068d28ce4f/extensions/cpp/syntaxes/cpp.embedded.macro.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/cpp-macro.txt` |
| `css` | https://github.com/microsoft/vscode/blob/af600487b1e94374d9f48f57cbf2cad24656b07f/extensions/css/syntaxes/css.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/css.txt` |
| `docker` | https://github.com/microsoft/vscode/blob/8270a86019db7551da42b71d15c6080a414d8c81/extensions/docker/syntaxes/docker.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/docker.txt` |
| `dotenv` | https://github.com/dotenv-org/dotenv-vscode/blob/3b4caf3398b3958b5fef8ef723c332eb1f30dfbb/syntaxes/dotenv.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/dotenv.txt` |
| `go` | https://github.com/microsoft/vscode/blob/091ef378baaa141c8bc4bbe9775d4cb3bd655a80/extensions/go/syntaxes/go.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/go.txt` |
| `graphql` | https://github.com/prisma-labs/vscode-graphql/blob/4569aef2364b42b6acd8188e4a6ca9b0ba3c6a1d/grammars/graphql.json | MIT | `ThirdPartyLicenses/TextMate/graphql.txt` |
| `groovy` | https://github.com/microsoft/vscode/blob/8fdf170a0850c1cc027382f31650aaf300d3ae2a/extensions/groovy/syntaxes/groovy.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/groovy.txt` |
| `html` | https://github.com/microsoft/vscode/blob/45324363153075dab0482312ae24d8c068d81e4f/extensions/html/syntaxes/html.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/html.txt` |
| `html-derivative` | https://github.com/microsoft/vscode/blob/4064f172528461afc6944383d07521f6a30da89c/extensions/html/syntaxes/html-derivative.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/html-derivative.txt` |
| `ini` | https://github.com/microsoft/vscode/blob/8fdf170a0850c1cc027382f31650aaf300d3ae2a/extensions/ini/syntaxes/ini.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/ini.txt` |
| `java` | https://github.com/microsoft/vscode/blob/3c86ede5f554f6e196c832394e126b291a1de606/extensions/java/syntaxes/java.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/java.txt` |
| `javascript` | https://github.com/microsoft/vscode/blob/210541906e5a96ab39f9c753f921b1bd35f4138b/extensions/javascript/syntaxes/JavaScript.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/javascript.txt` |
| `json` | https://github.com/microsoft/vscode/blob/d6af4893ed9a3545163a4cb748fa5548bd1e51a5/extensions/json/syntaxes/JSON.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/json.txt` |
| `json5` | https://github.com/mrmlnc/vscode-json5/blob/e884b89929103ff009322c393080ff45a4544e88/syntaxes/json5.json | MIT | `ThirdPartyLicenses/TextMate/json5.txt` |
| `kotlin` | https://github.com/fwcd/vscode-kotlin/blob/626e20d5c51a4379c4c0ee293aa89e58b5232aec/syntaxes/kotlin.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/kotlin.txt` |
| `markdown` | https://github.com/microsoft/vscode/blob/6d8ab9737d58fc5eaf07e2ae6553b38183a5de47/extensions/markdown-basics/syntaxes/markdown.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/markdown.txt` |
| `markdown-vue` | https://github.com/vuejs/language-tools/blob/784dd56026e07f1dadb9ef2498418eccbb3dee29/extensions/vscode/syntaxes/markdown-vue.json | MIT | `ThirdPartyLicenses/TextMate/markdown-vue.txt` |
| `mdx` | https://github.com/wooorm/markdown-tm-language/blob/c78b1e5df644d24fa76716bbe26f4b48a6fc1610/source.mdx.tmLanguage | MIT | `ThirdPartyLicenses/TextMate/mdx.txt` |
| `objective-c` | https://github.com/microsoft/vscode/blob/bd1abe08c38bb5deccf65610f8f3c03d2338d20d/extensions/objective-c/syntaxes/objective-c.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/objective-c.txt` |
| `python` | https://github.com/microsoft/vscode/blob/cf4c9e469d521fa5f33353737e8157eb0789ad02/extensions/python/syntaxes/MagicPython.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/python.txt` |
| `regexp` | https://github.com/MagicStack/MagicPython/blob/c9b3409deb69acec31bbf7913830e93a046b30cc/grammars/MagicRegExp.tmLanguage | MIT | `ThirdPartyLicenses/TextMate/regexp.txt` |
| `ruby` | https://github.com/microsoft/vscode/blob/af600487b1e94374d9f48f57cbf2cad24656b07f/extensions/ruby/syntaxes/ruby.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/ruby.txt` |
| `rust` | https://github.com/microsoft/vscode/blob/af600487b1e94374d9f48f57cbf2cad24656b07f/extensions/rust/syntaxes/rust.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/rust.txt` |
| `scss` | https://github.com/microsoft/vscode/blob/cf8d61ebd2f022f4ce8280171f0360d1fe0a206d/extensions/scss/syntaxes/scss.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/scss.txt` |
| `shellscript` | https://github.com/microsoft/vscode/blob/9473445f7d3dcb5c579f42ece8b6c18c43c63ed3/extensions/shellscript/syntaxes/shell-unix-bash.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/shellscript.txt` |
| `sql` | https://github.com/microsoft/vscode/blob/af600487b1e94374d9f48f57cbf2cad24656b07f/extensions/sql/syntaxes/sql.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/sql.txt` |
| `svelte` | https://github.com/sveltejs/language-tools/blob/2cfcc15b4c44dfc1128432e20ca663fe20bdd12e/packages/svelte-vscode/syntaxes/svelte.tmLanguage.src.yaml | MIT | `ThirdPartyLicenses/TextMate/svelte.txt` |
| `swift` | https://github.com/jtbandes/swift-tmlanguage/blob/2be007b6bc88e54a0edfd3c313ff31276edc923d/Swift.tmLanguage.yaml | MIT | `ThirdPartyLicenses/TextMate/swift.txt` |
| `toml` | https://github.com/textmate/toml.tmbundle/blob/e82b64c1e86396220786846201e9aa3f0a2d9ca2/Syntaxes/TOML.tmLanguage | LicenseRef-TextMate-Bundle | `ThirdPartyLicenses/TextMate/toml.txt` |
| `tsx` | https://github.com/microsoft/vscode/blob/210541906e5a96ab39f9c753f921b1bd35f4138b/extensions/typescript-basics/syntaxes/TypeScriptReact.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/tsx.txt` |
| `typescript` | https://github.com/microsoft/vscode/blob/210541906e5a96ab39f9c753f921b1bd35f4138b/extensions/typescript-basics/syntaxes/TypeScript.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/typescript.txt` |
| `vue` | https://github.com/vuejs/language-tools/blob/cd7a6e53d58111640f116d1e19f1c1cf06c7157d/extensions/vscode/syntaxes/vue.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/vue.txt` |
| `vue-directives` | https://github.com/vuejs/language-tools/blob/784dd56026e07f1dadb9ef2498418eccbb3dee29/extensions/vscode/syntaxes/vue-directives.json | MIT | `ThirdPartyLicenses/TextMate/vue-directives.txt` |
| `vue-interpolations` | https://github.com/vuejs/language-tools/blob/784dd56026e07f1dadb9ef2498418eccbb3dee29/extensions/vscode/syntaxes/vue-interpolations.json | MIT | `ThirdPartyLicenses/TextMate/vue-interpolations.txt` |
| `vue-sfc-style-variable-injection` | https://github.com/vuejs/language-tools/blob/e85556a2e4bf0d6c981bdbd95c8a0b1e85e7ae8a/extensions/vscode/syntaxes/vue-sfc-style-variable-injection.json | MIT | `ThirdPartyLicenses/TextMate/vue-sfc-style-variable-injection.txt` |
| `xml` | https://github.com/microsoft/vscode/blob/10a1d2a50a2882f5ae85bdb51eb04d3064fb9de9/extensions/xml/syntaxes/xml.tmLanguage.json | MIT | `ThirdPartyLicenses/TextMate/xml.txt` |
| `yaml` | https://github.com/textmate/yaml.tmbundle/blob/e54ceae3b719506dba7e481a77cea4a8b576ae46/Syntaxes/YAML.tmLanguage | MIT | `ThirdPartyLicenses/TextMate/yaml.txt` |

tm-grammars records no license for the TOML grammar. Its upstream bundle's
README grants permission to copy, use, modify, sell and distribute it
(2026-12-02). The YAML grammar's upstream directory places it under MIT in
`Syntaxes/YAML-license.txt` (2026-12-02). The retained files quote both texts.

The JSDoc and Markdown Inline grammars are written in this repository and
reuse rules of the JavaScript and Markdown grammars.

<!-- textmate-grammars:end -->

## vscode-textmate

The tokenizer in `Sources/RorkHighlighter/TextMate` is a Swift port of
vscode-textmate (https://github.com/microsoft/vscode-textmate) at `v9.4.0`.
vscode-textmate is licensed under MIT, Copyright (c) Microsoft Corporation.

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
