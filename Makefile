COMMIT  := $(shell GIT_CONFIG_GLOBAL=/dev/null git rev-parse --short=8 HEAD)
DATE    := $(or $(DATE),$(shell date '+%F'))
VER     := $(if $(VERSION),$(patsubst v%,%,$(VERSION)),$(shell date '+%Y.%m.%d').$(COMMIT)-SNAPSHOT)
REPO    := ghcr.io/baraverkstad/rapidcontext
TAG     := $(or $(VERSION),latest)
ARCH    := linux/amd64,linux/arm64
MAKE    := $(MAKE) --no-print-directory
MAVEN   := mvn --batch-mode --no-transfer-progress
BROWSER := chrome93,edge93,firefox92,safari15
LABEL = @label() { \
	    if [ -t 1 ]; then \
	        printf '\n\033[38;5;57m─\033[38;5;93m─\033[38;5;129m─ \033[38;5;165m✦\033[0m'; \
	        printf ' \033[1;38;2;255;255;255m%s\033[0m ' "$${*}"; \
	        printf '\033[38;5;39m✦ \033[38;5;33m─\033[38;5;27m─\033[38;5;21m─\033[0m\n'; \
	    else \
	        printf '\n─── ✦ %s ✦ ───\n' "$${*}"; \
	    fi; \
}; label

define FOREACH
    for DIR in src/plugin/*/; do \
        $(MAKE) -C $$DIR -f ../Makefile.plugin VERSION=$(VER) $(1) || exit ; \
    done
endef

all:
	$(LABEL) Makefile commands 🌈
	@grep -E -A 1 '^#' Makefile | awk 'BEGIN { RS = "--\n"; FS = "\n" }; { sub("#+ +", "", $$1); sub(":.*", "", $$2); printf " · make %-18s- %s\n", $$2, $$1}'
	$(LABEL) Release builds 🚀
	@echo ' · make VERSION=v2022.08 clean setup doc build test package publish'


# Cleanup intermediary files
clean:
	$(LABEL) Cleaning build files
	rm -rf package-lock.json node_modules/ \
		classes/ test/classes/ lib/*.jar test/lib/*.jar plugin/ target/ \
		src/plugin/system/files/js/*.min.* \
		src/plugin/help/files/app/help/*.min.* \
		doc.zip doc/js/* \
		tmp/ rapidcontext-*.zip
	find . -name .DS_Store -delete
	find doc/java -mindepth 1 -not -name "topics.json" -delete
	$(call FOREACH,clean)


# Setup development environment
setup: clean setup-npm setup-maven

setup-npm: CRYPTOJS_VER=$(shell node -p "require('./package.json').dependencies['crypto-js']")
setup-npm: JQUERY_VER=$(shell node -p "require('./package.json').dependencies.jquery")
setup-npm: HIGHLIGHT_VER=$(shell node -p "require('./package.json').dependencies['@highlightjs/cdn-assets']")
setup-npm: MARKED_VER=$(shell node -p "require('./package.json').dependencies.marked")
setup-npm: MERMAID_VER=$(shell node -p "require('./package.json').dependencies.mermaid")
setup-npm:
	$(LABEL) Setting up node/npm dependencies
	npm install --omit=optional
	npm list
	echo "require('./node_modules/crypto-js/md5.js'); module.exports = require('./node_modules/crypto-js/core.js');" | \
		npx esbuild --bundle --minify \
		--platform=browser --target=$(BROWSER) \
		--outfile=src/plugin/system/files/js/crypto-js-md5-$(CRYPTOJS_VER).min.js \
		--global-name=CryptoJS --format=iife
	sed '/sourceMappingURL/d' node_modules/jquery/dist/jquery.min.js > \
		src/plugin/system/files/js/jquery-$(JQUERY_VER).min.js
	echo "//# sourceMappingURL=https://cdn.jsdelivr.net/npm/jquery@$(JQUERY_VER)/dist/jquery.min.map" >> \
		src/plugin/system/files/js/jquery-$(JQUERY_VER).min.js
	sed '/sourceMappingURL/d' node_modules/@highlightjs/cdn-assets/highlight.min.js > \
		src/plugin/help/files/app/help/highlight-$(HIGHLIGHT_VER).min.js
	# No source map available for highlight.js
	sed '/sourceMappingURL/d' node_modules/marked/lib/marked.umd.js > \
		src/plugin/help/files/app/help/marked-$(MARKED_VER).min.js
	echo "//# sourceMappingURL=https://cdn.jsdelivr.net/npm/marked@$(MARKED_VER)/lib/marked.umd.js.map" >> \
		src/plugin/help/files/app/help/marked-$(MARKED_VER).min.js
	sed '/sourceMappingURL/d' node_modules/mermaid/dist/mermaid.min.js > \
		src/plugin/help/files/app/help/mermaid-$(MERMAID_VER).min.js
	echo "//# sourceMappingURL=https://cdn.jsdelivr.net/npm/mermaid@$(MERMAID_VER)/dist/mermaid.min.js.map" >> \
		src/plugin/help/files/app/help/mermaid-$(MERMAID_VER).min.js

setup-maven:
	$(LABEL) Setting up Maven dependencies
	$(MAVEN) dependency:tree dependency:copy-dependencies \
		-Drevision=$(VER) \
		-Dmdep.useSubDirectoryPerScope=true
	cp target/dependency/compile/*.jar lib/
	cp target/dependency/test/*.jar test/lib/
	cp target/dependency/runtime/mariadb-*.jar src/plugin/jdbc/lib
	cp target/dependency/runtime/postgresql-*.jar src/plugin/jdbc/lib


# Compile source and build plug-ins
build: build-java build-plugins

build-java:
	$(LABEL) Building Java
	rm -rf classes/ lib/rapidcontext-*.jar
	mkdir -p classes/
	javac -d "classes" -classpath "lib/*" --release 25 \
		-sourcepath "src/java" \
		-g -deprecation \
		-Xlint:all,-path,-serial \
		-Xdoclint:all,-missing \
		$(shell find src/java -name '*.java')
	mkdir -p classes/META-INF/
	echo "Package-Title: rapidcontext" >> classes/META-INF/MANIFEST.MF
	echo "Package-Version: $(VER)" >> classes/META-INF/MANIFEST.MF
	echo "Package-Date: $(DATE)" >> classes/META-INF/MANIFEST.MF
	echo "Main-Class: org.rapidcontext.app.Main" >> classes/META-INF/MANIFEST.MF
	echo "Class-Path: ." >> classes/META-INF/MANIFEST.MF
	ls lib/*.jar | xargs -L1 | sed 's|lib/|  |' >> classes/META-INF/MANIFEST.MF
	jar -c -f lib/rapidcontext-$(VER).jar -m classes/META-INF/MANIFEST.MF -C classes/ . -C src/java .

build-plugins: CLASSPATH=$(wildcard $(PWD)/lib/rapidcontext-*.jar)
build-plugins:
	$(LABEL) Building plug-ins
	rm -rf plugin/ src/plugin/system/files/js/rapidcontext.*.min.*
	mkdir -p plugin/
	npx esbuild --bundle --minify \
		--platform=browser --target=$(BROWSER) \
		--outfile=src/plugin/system/files/js/rapidcontext.$(VER).min.js \
		--sourcemap \
		src/plugin/system/files/js/rapidcontext/index.mjs
	$(call FOREACH,all)
	$(LABEL) Assembling plug-ins
	cp src/plugin/*/*.plugin plugin/
	for FILE in plugin/*.plugin ; do mv $$FILE $${FILE%-$(VER).plugin}.plugin ; done
	mkdir -p plugin/local/
	unzip -d plugin/local plugin/local.plugin
	rm -f plugin/local.plugin


# Generate API documentation
doc: doc-java doc-js
	rm -f doc.zip
	cd doc/ && zip -rq9 ../doc.zip .

doc-java:
	$(LABEL) Generating Java documentation
	find doc/java -mindepth 1 -not -name "topics.json" -delete
	javadoc -quiet -d "doc/java" -classpath "lib/*" --release 25 \
		-sourcepath "src/java" -subpackages "org.rapidcontext" \
		-group "Application Layer" "org.rapidcontext.app:org.rapidcontext.app.*" \
		-group "Core Library Layer" "org.rapidcontext.core:org.rapidcontext.core.*" \
		-group "Utilities Layer" "org.rapidcontext.util:org.rapidcontext.util.*" \
		-version -use -windowtitle "RapidContext $(VER) Java API" \
		-stylesheetfile "share/javadoc/stylesheet.css" \
		-Xdoclint:all

doc-js:
	$(LABEL) Generating JavaScript documentation
	rm -rf doc/js/
	mkdir -p doc/js/
	npx jsdoc -c .jsdoc.json -t share/jsdoc-template-rapidcontext/ -d doc/js/ -r src/plugin/system/files/js/
	sed -i.bak -e 's/[[:space:]]*$$//' doc/js/*.html
	rm -f doc/js/*.bak


# Run tests & code style checks
test: test-css test-html test-js test-java-unit test-java-integration

test-css:
	$(LABEL) Checking CSS
	npx stylelint 'src/plugin/*/files/**/*.css' 'share/**/*.css' '!**/*.min.css' '!src/plugin/help/files/doc/external/**'

test-html:
	$(LABEL) Checking HTML
	npx html-validate 'doc/*.html' 'src/plugin/*/files/index.tmpl'

test-js:
	$(LABEL) Checking and testing JavaScript
	npx eslint --fix
	node --import ./test/src/js/loader.mjs --test 'test/**/*.test.mjs'

test-java-unit: test-java-compile
	$(LABEL) Running Java unit tests
	java -classpath "lib/*:test/lib/*:test/classes:test/src/java" \
		-Djava.util.logging.config.file=test/lib/logging.properties \
		org.junit.runner.JUnitCore $(shell cat test/classes/unit-test.lst)

test-java-integration: LOCAL_DIR=tmp/integration
test-java-integration: test-java-compile
	$(LABEL) Running Java integration tests
	rm -rf $(LOCAL_DIR)
	mkdir -p $(LOCAL_DIR)
	cp -r test/integration/* $(LOCAL_DIR)/
	java -classpath "lib/*:test/lib/*:test/classes:test/src/java" \
		-Djava.util.logging.config.file=test/lib/logging.properties \
		org.junit.runner.JUnitCore $(shell cat test/classes/integration-test.lst)

test-java-compile:
	$(LABEL) Compiling Java tests
	rm -rf test/classes/ tmp/test/
	mkdir -p test/classes/ tmp/test/
	javac -d "test/classes" -classpath "lib/*:test/lib/*" --release 25 \
		-sourcepath "test/src/java" \
		-g -deprecation \
		-Xlint:all,-path,-serial \
		-Xdoclint:all,-missing \
		$(shell find test/src/java -name '*.java')
	find test/classes -name "*Test.class" ! -name "*IntegrationTest.class" | \
		sed -e 's|test/classes/||' -e 's|.class||' -e 's|/|.|g' | \
		xargs > test/classes/unit-test.lst
	find test/classes -name "*IntegrationTest.class" | \
		sed -e 's|test/classes/||' -e 's|.class||' -e 's|/|.|g' | \
		xargs > test/classes/integration-test.lst


# Package for distribution
package:
	$(LABEL) Packaging distribution
	rm -rf tmp/rapidcontext-*/ rapidcontext-2*.zip
	mkdir -p tmp/rapidcontext-$(VER)/
	cp -r *.md bin lib plugin share tmp/rapidcontext-$(VER)/
	cd tmp/ && zip -rq9 ../rapidcontext-$(VER).zip rapidcontext-$(VER)


# Publish to Docker and Maven
publish: publish-docker publish-maven

publish-docker: package
	$(LABEL) Publishing to Docker repository 📦
	rm -rf tmp/docker/
	mkdir -p tmp/docker/
	cp -r share/docker/* tmp/docker/
	cp rapidcontext-$(VER).zip tmp/docker/
	cd tmp/docker && docker buildx build . -t $(REPO):$(TAG) --build-arg VERSION=$(VER) --platform $(ARCH) --push

publish-maven:
	$(LABEL) Publishing to Maven repository 📦
	$(MAVEN) deploy:deploy-file \
		-DgroupId=org.rapidcontext \
		-DartifactId=rapidcontext-api \
		-Dversion=$(VER) \
		-Dpackaging=jar \
		-Dfile=lib/rapidcontext-$(VER).jar \
		-DupdateReleaseInfo=$(if $(VERSION),true,false) \
		-DuniqueVersion=$(if $(VERSION),true,false) \
		-DrepositoryId=github \
		-Durl=https://maven.pkg.github.com/baraverkstad/rapidcontext


# Run local development server
run: BUILTINS=$(shell cd plugin && ls *.plugin)
run: JAVA_LOGGING="-Djava.util.logging.config.file=lib/logging.properties"
run: JETTY_PARAMS="-Dorg.eclipse.jetty.server.Request.maxFormContentSize=1000000"
run: build
	$(LABEL) Starting local development server
	mkdir -p tmp/run/
	rm -f $(BUILTINS:%=tmp/run/plugin/%)
	JAVA_TOOL_OPTIONS="$(JAVA_LOGGING) $(JETTY_PARAMS)" \
		java -jar lib/rapidcontext-$(VER).jar --server --port 8080 --local tmp/run

run-docker: build package
	$(LABEL) Starting Docker development server
	mkdir -p tmp/docker/
	cp -r share/docker/* tmp/docker/
	cp rapidcontext-$(VER).zip tmp/docker/
	cd tmp/docker && docker compose build --build-arg VERSION=$(VER) --pull
	cd tmp/docker && docker compose run --rm --service-ports rapidcontext


# List outdated external dependencies
outdated:
	$(LABEL) node/npm dependencies
	@npm outdated || true
	$(LABEL) Maven dependencies
	@mkdir -p target
	@$(MAVEN) versions:display-dependency-updates \
		--quiet \
		-Drevision=$(VER) \
		-Dversions.outputFile=target/dependency-updates.txt \
		-Dversions.overwriteOutput=true
	@cat target/dependency-updates.txt
	$(LABEL) Container image
	@grep '^FROM ' share/docker/Dockerfile
	$(LABEL) GitHub Actions
	@grep '"X-GitHub-Api-Version"' .github/scripts/*.py | \
		sed -E 's/^[[:space:]]*/  /' | sort -u
	@grep -h '^[[:space:]]*uses:' .github/workflows/*.yml | \
		sed -E 's/^[[:space:]]*uses:[[:space:]]*/  /' | sort -u


shell: build
	jshell --class-path "lib/*:$(CLASSPATH)" test/jshell/bootstrap.jshell

fix-copyright:
	git grep -PIlwz Copyright -- ':!doc/external/*' | \
		xargs -0 -n 1 sed -i.bak -E -e 's/(20[0-9]{2})-20[0-9]{2}/\1-2026/'
	find . -name "*.bak" -delete

fix-trailing-space:
	git grep -PIlz '\s+$$' -- ':!*.bat' ':!src/plugin/system/files/fonts' | \
		xargs -0 -n 1 sed -i.bak -E -e 's/[[:space:]]*$$//'
	find . -name "*.bak" -delete
