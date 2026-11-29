TALOS_VERSION ?= v1.14.7
OWNER ?= coffee-the-dev
EXT_IMAGE ?= ghcr.io/$(OWNER)/talos-ext-amd-pmf:$(TALOS_VERSION)
INSTALLER_IMAGE ?= ghcr.io/$(OWNER)/talos-strix-installer:$(TALOS_VERSION)
IMAGER_IMAGE ?= ghcr.io/siderolabs/imager:$(TALOS_VERSION)
OUT_DIR ?= _out

.PHONY: build-ext push-ext build-installer push-installer verify clean

build-ext:
	docker buildx build --platform=linux/amd64 --load -t $(EXT_IMAGE) .

push-ext:
	docker buildx build --platform=linux/amd64 --push -t $(EXT_IMAGE) .

verify: build-ext
	@cid=$$(docker create --platform=linux/amd64 $(EXT_IMAGE) /true); \
	mkdir -p $(OUT_DIR)/verify; \
	docker export "$$cid" | tar -x -C $(OUT_DIR)/verify; \
	docker rm "$$cid" >/dev/null; \
	cat $(OUT_DIR)/verify/manifest.yaml; \
	ls -la $(OUT_DIR)/verify/rootfs/usr/lib/modules/6.18.65-talos/extra/

build-installer:
	mkdir -p $(OUT_DIR)
	@DOCKER_CFG=""; \
	if [ -f "$$HOME/.docker/config.json" ]; then \
		DOCKER_CFG="-v $$HOME/.docker/config.json:/root/.docker/config.json:ro"; \
	fi; \
	docker run --rm --platform=linux/amd64 \
		$$DOCKER_CFG \
		-v $(CURDIR)/$(OUT_DIR):/out \
		$(IMAGER_IMAGE) metal-installer \
		--arch amd64 \
		--extra-kernel-arg=-module.sig_enforce \
		--extra-kernel-arg=module.sig_enforce=0 \
		--extra-kernel-arg=iommu=pt \
		--extra-kernel-arg=ttm.pages_limit=29360128 \
		--extra-kernel-arg=ttm.page_pool_size=29360128 \
		--system-extension-image ghcr.io/siderolabs/amd-ucode:20261019 \
		--system-extension-image ghcr.io/siderolabs/amdgpu:20261019-$(TALOS_VERSION) \
		--system-extension-image ghcr.io/siderolabs/amd-npu:20261019-$(TALOS_VERSION) \
		--system-extension-image ghcr.io/siderolabs/realtek-firmware:20261019 \
		--system-extension-image ghcr.io/siderolabs/thunderbolt:$(TALOS_VERSION) \
		--system-extension-image $(EXT_IMAGE)
	@LOADED=$$(docker load -i $(OUT_DIR)/installer-amd64.tar | awk '/Loaded image:/ {print $$NF}'); \
	echo "Tagging $$LOADED -> $(INSTALLER_IMAGE)"; \
	docker tag "$$LOADED" $(INSTALLER_IMAGE)

push-installer: build-installer
	docker push $(INSTALLER_IMAGE)

clean:
	rm -rf $(OUT_DIR)
