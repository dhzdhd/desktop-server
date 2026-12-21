FROM alpine:3.21

ARG TOFU_VERSION=1.13.12

RUN apk add --no-cache bash python3 docker-cli ansible-core openssh-client ca-certificates curl unzip \
 && curl -fsSL -o /tmp/tofu.zip "https://github.com/opentofu/opentofu/releases/download/v${TOFU_VERSION}/tofu_${TOFU_VERSION}_linux_amd64.zip" \
 && unzip /tmp/tofu.zip tofu -d /usr/local/bin \
 && rm /tmp/tofu.zip \
 && tofu version
