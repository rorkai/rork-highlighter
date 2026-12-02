# Third-Party Notices

Rork Highlighter includes or depends on the permissively licensed software
listed below. Each component remains under its original license.

## SwiftTreeSitter

Rork Highlighter depends on
https://github.com/rorkai/swift-tree-sitter at `0.25.1-rork.3`.
SwiftTreeSitter is licensed under BSD-3-Clause.

Copyright (c) 2021, Chime

All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this
   list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright notice,
   this list of conditions and the following disclaimer in the documentation
   and/or other materials provided with the distribution.
3. Neither the name of the copyright holder nor the names of its contributors
   may be used to endorse or promote products derived from this software
   without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR
ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES,
LOSS OF USE, DATA, OR PROFITS, OR BUSINESS INTERRUPTION HOWEVER CAUSED AND ON
ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
INCLUDING NEGLIGENCE OR OTHERWISE ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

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

## MIT-licensed components

The common parser pack retains exact upstream license files under
`ThirdPartyLicenses`. `LanguagePack.json` records the source files copied from
each revision, and `LanguagePack.lock.json` records their SHA-256 digests.

| Component | Source and revision | Copyright notice | Retained license |
| --- | --- | --- | --- |
| Tree-sitter runtime | https://github.com/tree-sitter/tree-sitter at the `0.25.x` version selected by SwiftPM | Copyright (c) 2018 Max Brunsfeld | The MIT text below |
| vscode-textmate, ported to Swift in `Sources/RorkHighlighter/TextMate` | https://github.com/microsoft/vscode-textmate at `v9.4.0` | Copyright (c) Microsoft Corporation | The MIT text below |
| tree-sitter-astro | https://github.com/virchau13/tree-sitter-astro at `213f6e6973d9b456c6e50e86f19f66877e7ef0ee` | Copyright (c) 2022 Vir Chaudhury | `ThirdPartyLicenses/astro.txt` |
| tree-sitter-bash | https://github.com/tree-sitter/tree-sitter-bash at `a06c2e4415e9bc0346c6b86d401879ffb44058f7` | Copyright (c) 2017 Max Brunsfeld | `ThirdPartyLicenses/bash.txt` |
| tree-sitter-c | https://github.com/tree-sitter/tree-sitter-c at `b780e47fc780ddc8da13afa35a3f4ed5c157823d` | Copyright (c) 2014 Max Brunsfeld | `ThirdPartyLicenses/c.txt` |
| tree-sitter-cpp | https://github.com/tree-sitter/tree-sitter-cpp at `f41e1a044c8a84ea9fa8577fdd2eab92ec96de02` | Copyright (c) 2014 Max Brunsfeld | `ThirdPartyLicenses/cpp.txt` |
| tree-sitter-css | https://github.com/tree-sitter/tree-sitter-css at `dda5cfc5722c429eaba1c910ca32c2c0c5bb1a3f` | Copyright (c) 2018 Max Brunsfeld | `ThirdPartyLicenses/css.txt` |
| tree-sitter-dockerfile | https://github.com/camdencheek/tree-sitter-dockerfile at `868e44ce378deb68aac902a9db68ff82d2299dd0` | Copyright (c) 2021 Camden Cheek | `ThirdPartyLicenses/dockerfile.txt` |
| tree-sitter-dotenv | https://github.com/pnx/tree-sitter-dotenv at `8b1dad881974a7c1a7e3cb1f55b3a9b38ddec3ec` | Copyright (c) 2024 Henrik Hautakoski | `ThirdPartyLicenses/dotenv.txt` |
| tree-sitter-go | https://github.com/tree-sitter/tree-sitter-go at `1547678a9da59885853f5f5cc8a99cc203fa2e2c` | Copyright (c) 2014 Max Brunsfeld | `ThirdPartyLicenses/go.txt` |
| tree-sitter-graphql parser | https://github.com/joowani/tree-sitter-graphql at `46ccd8e114739a158e3e38e7e372803b17a9e7da` | Copyright (c) 2025 Joohwan Oh | `ThirdPartyLicenses/graphql.txt` |
| tree-sitter-graphql queries | https://github.com/bkegley/tree-sitter-graphql at `5e66e961eee421786bdda8495ed1db045e06b5fe` | Copyright (c) 2021 bkegley | `ThirdPartyLicenses/graphql-queries.txt` |
| tree-sitter-groovy | https://github.com/murtaza64/tree-sitter-groovy at `deb0dcf8c4544f07564060f6e9b9f6e4b0bfc27d` | Copyright (c) 2024 Murtaza Javaid | `ThirdPartyLicenses/groovy.txt` |
| tree-sitter-html | https://github.com/tree-sitter/tree-sitter-html at `5a5ca8551a179998360b4a4ca2c0f366a35acc03` | Copyright (c) 2014 Max Brunsfeld | `ThirdPartyLicenses/html.txt` |
| tree-sitter-java | https://github.com/tree-sitter/tree-sitter-java at `94703d5a6bed02b98e438d7cad1136c01a60ba2c` | Copyright (c) 2017 Ayman Nadeem | `ThirdPartyLicenses/java.txt` |
| tree-sitter-javascript | https://github.com/tree-sitter/tree-sitter-javascript at `44c892e0be055ac465d5eeddae6d3e194424e7de` | Copyright (c) 2014 Max Brunsfeld | `ThirdPartyLicenses/javascript.txt` |
| tree-sitter-javascript TypeScript queries | https://github.com/tree-sitter/tree-sitter-javascript at `3a837b6f3658ca3618f2022f8707e29739c91364` | Copyright (c) 2014 Max Brunsfeld | `ThirdPartyLicenses/javascript-typescript-queries.txt` |
| tree-sitter-jsdoc | https://github.com/tree-sitter/tree-sitter-jsdoc at `658d18dcdddb75c760363faa4963427a7c6b52db` | Copyright (c) 2018 Max Brunsfeld | `ThirdPartyLicenses/jsdoc.txt` |
| tree-sitter-json | https://github.com/tree-sitter/tree-sitter-json at `ee35a6ebefcef0c5c416c0d1ccec7370cfca5a24` | Copyright (c) 2014 Max Brunsfeld | `ThirdPartyLicenses/json.txt` |
| tree-sitter-json5 | https://github.com/Joakker/tree-sitter-json5 at `8cb4114a4d7e5bab75d74466422e032de31d83df` | Copyright (c) 2021 Joaquín Andrés León Ulloa | `ThirdPartyLicenses/json5.txt` |
| tree-sitter-kotlin | https://github.com/fwcd/tree-sitter-kotlin at `e1a2d5ad1f61f5740677183cd4125bb071cd2f30` | Copyright (c) 2019 fwcd | `ThirdPartyLicenses/kotlin.txt` |
| tree-sitter-markdown | https://github.com/tree-sitter-grammars/tree-sitter-markdown at `f969cd3ae3f9fbd4e43205431d0ae286014c05b5` | Copyright (c) 2021 Matthias Deiml | `ThirdPartyLicenses/markdown.txt` |
| tree-sitter-mdx | https://github.com/srazzak/tree-sitter-mdx at `3aa29e8de1bf0213948a04fe953039b6ab73777b` | Copyright (c) 2025 Suhail Razzak | `ThirdPartyLicenses/mdx.txt` |
| tree-sitter-objc | https://github.com/tree-sitter-grammars/tree-sitter-objc at `18802acf31d0b5c1c1d50bdbc9eb0e1636cab9ed` | Copyright (c) 2023 Amaan Qureshi | `ThirdPartyLicenses/objc.txt` |
| tree-sitter-properties | https://github.com/tree-sitter-grammars/tree-sitter-properties at `579b62f5ad8d96c2bb331f07d1408c92767531d9` | Copyright (c) 2023 ObserverOfTime | `ThirdPartyLicenses/properties.txt` |
| tree-sitter-python | https://github.com/tree-sitter/tree-sitter-python at `293fdc02038ee2bf0e2e206711b69c90ac0d413f` | Copyright (c) 2016 Max Brunsfeld | `ThirdPartyLicenses/python.txt` |
| tree-sitter-regex | https://github.com/tree-sitter/tree-sitter-regex at `b2ac15e27fce703d2f37a79ccd94a5c0cbe9720b` | Copyright (c) 2014 Max Brunsfeld | `ThirdPartyLicenses/regex.txt` |
| tree-sitter-ruby | https://github.com/tree-sitter/tree-sitter-ruby at `71bd32fb7607035768799732addba884a37a6210` | Copyright (c) 2016 Rob Rix | `ThirdPartyLicenses/ruby.txt` |
| tree-sitter-rust | https://github.com/tree-sitter/tree-sitter-rust at `77a3747266f4d621d0757825e6b11edcbf991ca5` | Copyright (c) 2017 Maxim Sokolov | `ThirdPartyLicenses/rust.txt` |
| tree-sitter-scss | https://github.com/cortexkit/tree-sitter-scss at `0254de4cfbf81d152447aa14285d931adf4ab0f3` | Copyright (c) 2024 Amaan Qureshi | `ThirdPartyLicenses/scss.txt` |
| tree-sitter-sql | https://github.com/DerekStride/tree-sitter-sql at `851e9cb257ba7c66cc8c14214a31c44d2f1e954e` | Copyright (c) 2021 Derek Stride | `ThirdPartyLicenses/sql.txt` |
| tree-sitter-svelte | https://github.com/tree-sitter-grammars/tree-sitter-svelte at `774a65aea563accc35f5d45fafa4d96ec5761f57` | Copyright (c) 2024 Amaan Qureshi | `ThirdPartyLicenses/svelte.txt` |
| tree-sitter-swift | https://github.com/rorkai/tree-sitter-swift at `0ed204e83db1ef3c680f0a037bc14919f5cc726f` | Copyright (c) 2021 alex-pinkus | `ThirdPartyLicenses/swift.txt` |
| tree-sitter-toml | https://github.com/tree-sitter-grammars/tree-sitter-toml at `64b56832c2cffe41758f28e05c756a3a98d16f41` | Copyright (c) Ika | `ThirdPartyLicenses/toml.txt` |
| tree-sitter-typescript | https://github.com/tree-sitter/tree-sitter-typescript at `f975a621f4e7f532fe322e13c4f79495e0a7b2e7` | Copyright (c) 2017 Max Brunsfeld | `ThirdPartyLicenses/typescript.txt` |
| tree-sitter-vue | https://github.com/tree-sitter-grammars/tree-sitter-vue at `ce8011a414fdf8091f4e4071752efc376f4afb08` | Copyright (c) 2024 Amaan Qureshi | `ThirdPartyLicenses/vue.txt` |
| tree-sitter-xml | https://github.com/tree-sitter-grammars/tree-sitter-xml at `4b64dd3a03ec002258d6268d712fd93716d6ab57` | Copyright (c) 2023 ObserverOfTime | `ThirdPartyLicenses/xml.txt` |
| tree-sitter-yaml | https://github.com/tree-sitter-grammars/tree-sitter-yaml at `7708026449bed86239b1cd5bce6e3c34dbca6415` | Copyright (c) 2024 tree-sitter-grammars contributors and Copyright (c) 2019-2021 Ika | `ThirdPartyLicenses/yaml.txt` |

The following MIT license text applies to every component in the table.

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
