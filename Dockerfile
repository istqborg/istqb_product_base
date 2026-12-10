ARG MARKDOWN_VERSION=latest-minimal
FROM witiko/markdown:$MARKDOWN_VERSION
RUN <<EOF
set -ex
# Install OS dependencies
apt -qy update
apt -qy install --no-install-recommends chromium composer default-jre-headless git nodejs npm pandoc php-cli php-mbstring php-xml poppler-utils python3 python3-pip retry wget
# Configure Git to consider all directories safe
git config --system --add safe.directory '*'
EOF
# Copy the template
COPY . /opt/istqb_product_base
RUN <<EOF
set -ex
# Install TeX Live dependencies
retry -t 30 -d 60 tlmgr update --self --all
retry -t 30 -d 60 tlmgr install $(sort -u /opt/istqb_product_base/DEPENDS.txt)
tlmgr path add
# Generate the font names database of LuaLaTeX, so that CI jobs don't have to
luaotfload-tool --update
EOF
RUN <<EOF
set -ex
# Install Python packages
pip install -r /opt/istqb_product_base/requirements.txt --break-system-packages
EOF
RUN <<EOF
set -ex
# Install PDFToolkit, which derives HTML from tagged PDF, see pdftoolkit/pdf-to-html.php
composer install --working-dir=/opt/istqb_product_base/pdftoolkit --no-dev --no-interaction --classmap-authoritative
EOF
RUN <<EOF
set -ex
# Install EPUBCheck and DAISY Ace, which check EPUB documents
wget --inet4-only -O /tmp/epubcheck.zip https://github.com/w3c/epubcheck/releases/download/v5.4.0/epubcheck-5.4.0.zip
echo '33350c61038e71dfb3d45a76aed04bf5481e6d5500cb780f6e98db8bbd15a28c  /tmp/epubcheck.zip' | sha256sum -c
unzip -q /tmp/epubcheck.zip -d /tmp/epubcheck
mv /tmp/epubcheck/epubcheck-5.4.0 /opt/epubcheck
rm -rf /tmp/epubcheck.zip /tmp/epubcheck
# DAISY Ace uses Chromium from Debian rather than a Chrome downloaded by Puppeteer, see PUPPETEER_EXECUTABLE_PATH below
PUPPETEER_SKIP_DOWNLOAD=true npm install --global @daisy/ace-cli@1.4.6
EOF
ENV PUPPETEER_EXECUTABLE_PATH=/usr/bin/chromium
RUN <<EOF
set -ex
# Install LibreOffice
wget --inet4-only -O- http://downloadarchive.documentfoundation.org/libreoffice/old/7.3.7.2/deb/x86_64/LibreOffice_7.3.7.2_Linux_x86-64_deb.tar.gz | tar xzv
dpkg -iR LibreOffice_7.3.7.2_Linux_x86-64_deb/DEBS/
rm -rf LibreOffice_7.3.7.2_Linux_x86-64_deb
EOF
RUN <<EOF
set -ex
ln -s /usr/local/bin/libreoffice7.3 /usr/local/bin/libreoffice
EOF
# Install the script `istqb-template`
COPY <<EOF /usr/local/bin/istqb-template
#!/bin/bash
python3 /opt/istqb_product_base/template.py \"\$@\"
exit $?
EOF
RUN <<EOF
set -ex
chmod +x /usr/local/bin/istqb-template
EOF
RUN <<EOF
set -ex
# Validate and fixup the template
cd /opt/istqb_product_base
istqb-template validate-files all
istqb-template fixup-line-endings
istqb-template convert-eps-to-pdf
istqb-template convert-xlsx-to-pdf
EOF
ENTRYPOINT ["/usr/local/bin/istqb-template"]
