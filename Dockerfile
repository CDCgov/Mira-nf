####################################################################################################
#BUILD SINGULARITY
####################################################################################################
FROM debian:bookworm-slim AS singularity-builder

ENV GO_VERSION=1.26.4
ENV SINGULARITY_VERSION=4.4.0

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    autoconf \
    automake \
    libtool \
    pkg-config \
    libfuse-dev \
    libseccomp-dev \
    squashfs-tools \
    uidmap \
    zlib1g-dev \
    libsubid-dev \
    curl \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Add custom CA properly
COPY .certs/ca.crt /usr/local/share/ca-certificates/ca.crt

RUN cat /usr/local/share/ca-certificates/ca.crt >> /etc/ssl/certs/ca.crt && update-ca-certificates

############# Install Singularity with GO ##################
# GO_VERSION has to be the most up to date version or it will fail

# Set by BuildKit to the architecture being built (amd64 or arm64)
ARG TARGETARCH

RUN curl -fL https://go.dev/dl/go${GO_VERSION}.linux-${TARGETARCH}.tar.gz -o go.tgz \
    && tar -C /usr/local -xzf go.tgz \
    && rm go.tgz \
    && PATH=/usr/local/go/bin:$PATH \
    && curl -fL https://github.com/sylabs/singularity/releases/download/v${SINGULARITY_VERSION}/singularity-ce-${SINGULARITY_VERSION}.tar.gz -o s.tgz \
    && tar -xzf s.tgz \
    && cd singularity-ce-${SINGULARITY_VERSION} \
    && ./mconfig \
    && make -C builddir \
    && make -C builddir install \
    && rm -rf /usr/local/go s.tgz singularity-ce-${SINGULARITY_VERSION}

####################################################################################################
# BUILD MIRA-NF IMAGE
####################################################################################################
FROM debian:bookworm-slim AS builder

# Copy singularity from builder stage
COPY --from=singularity-builder /usr/local/bin/singularity /usr/local/bin/
COPY --from=singularity-builder /usr/local/libexec/singularity /usr/local/libexec/singularity
COPY --from=singularity-builder /usr/local/etc/singularity /usr/local/etc/singularity
COPY --from=singularity-builder /usr/local/var/singularity /usr/local/var/singularity

# Install CA packages
RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    vim \
    tar \
    curl \
    procps \
    openjdk-17-jre \
    dos2unix \
    fuse3 \
    runc \
    squashfs-tools \
    uidmap \
    python3.11 \
    python3-pip \
    python3-setuptools \
    && rm -rf /var/lib/apt/lists/*

# Debian puts Java in an architecture-specific directory, so link it to a common path
ARG TARGETARCH
RUN ln -sfn /usr/lib/jvm/java-17-openjdk-${TARGETARCH} /usr/lib/jvm/java-17-openjdk

# Add custom CA to both the system and Java truststores.
# Java imports only one certificate per file, so split the bundle first.
# The final grep fails the build if nothing reached the Java truststore.
COPY .certs/ca.crt /tmp/org-ca.crt

RUN awk '/-----BEGIN CERTIFICATE-----/{f=sprintf("/usr/local/share/ca-certificates/org-ca-%02d.crt", ++n)} f{print > f} /-----END CERTIFICATE-----/{close(f); f=""}' /tmp/org-ca.crt \
    && update-ca-certificates \
    && keytool -list -cacerts -storepass changeit | grep "debian:org-ca-" \
    && rm /tmp/org-ca.crt

# Create environment variable to get base python version
ARG python_version
ENV python_version=${python_version:-python3.10}

# Update pip and setuptools and then install python packages
RUN pip install --no-cache-dir --upgrade pip --break-system-packages

############# Install nextflow packages ##################

# Create nextflow directories
ENV JAVA_HOME=/usr/lib/jvm/java-17-openjdk
ENV PATH="$JAVA_HOME/bin:$PATH"
ENV HOME=/root

# Must match the plugin version declared in nextflow.config
ARG NF_SCHEMA_VERSION=2.3.0

# Pull Nextflow and its plugins
RUN mkdir -p /root/.nextflow/framework/25.10.4 \
    && curl -fL https://github.com/nextflow-io/nextflow/releases/download/v25.10.4/nextflow -o /usr/local/bin/nextflow \
    && chmod +x /usr/local/bin/nextflow \
    && curl -fL https://www.nextflow.io/releases/v25.10.4/nextflow-25.10.4-one.jar \
    -o /root/.nextflow/framework/25.10.4/nextflow-25.10.4-one.jar \
    && nextflow -version \
    && nextflow plugin install nf-schema@${NF_SCHEMA_VERSION} \
    && test -d /root/.nextflow/plugins/nf-schema-${NF_SCHEMA_VERSION}

# Use the baked-in plugins; do not contact the registry at run time
ENV NXF_OFFLINE=true

############# Set up MIRA-NF ##################

# Project directory
ENV PROJECT_DIR=/MIRA-NF

# Copy project files
COPY . ${PROJECT_DIR}

# Tool images baked into the sandboxes below. These defaults must match the *_image params in
# nextflow.config, which is the single source of truth for every other profile. The dev image
# build overrides MIRA_OXIDE_IMAGE with ghcr.io/cdcgov/mira-oxide:dev. Sandbox DIRECTORY names
# are deliberately unversioned so conf/container.config never changes on a version bump.
ARG MIRA_OXIDE_IMAGE=ghcr.io/cdcgov/mira-oxide:v1.6.2
ARG IRMA_CORE_IMAGE=ghcr.io/cdcgov/irma-core:v0.12.1
ARG IRMA_IMAGE=cdcgov/irma:v1.4.0
ARG DAIS_RIBOSOME_IMAGE=cdcgov/dais-ribosome:v2.2.0
ARG NEXTCLADE_IMAGE=nextstrain/nextclade:3.31.0

# Pull Singularity images and convert to sandboxes
RUN mkdir -p ${PROJECT_DIR}/sandboxes \
    && chmod -R 777 ${PROJECT_DIR}/sandboxes \
    && singularity build --sandbox ${PROJECT_DIR}/sandboxes/dais-ribosome  docker://${DAIS_RIBOSOME_IMAGE} \
    && singularity build --sandbox ${PROJECT_DIR}/sandboxes/irma           docker://${IRMA_IMAGE} \
    && singularity build --sandbox ${PROJECT_DIR}/sandboxes/irma-core      docker://${IRMA_CORE_IMAGE} \
    && singularity build --sandbox ${PROJECT_DIR}/sandboxes/mira-oxide     docker://${MIRA_OXIDE_IMAGE} \
    && singularity build --sandbox ${PROJECT_DIR}/sandboxes/nextclade      docker://${NEXTCLADE_IMAGE} \
    && chmod -R 777 ${PROJECT_DIR}/sandboxes

RUN rm -rf ${PROJECT_DIR}/fastqc \
    && rm -rf ${PROJECT_DIR}/multiqc \
    && rm -rf ${PROJECT_DIR}/.github \
    && rm -rf ${PROJECT_DIR}/.vscode \
    && rm -rf ${PROJECT_DIR}/samples

############# Set up working directory ##################

ENV WORKDIR=/data

# Create directory explicitly (fixes VOLUME error)
RUN mkdir -p ${WORKDIR}

# Docker volume
VOLUME ["/data"]

# Set working directory
WORKDIR /data

# Export project directory to PATH
ENV PATH="${PATH}:${PROJECT_DIR}"
