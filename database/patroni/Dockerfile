FROM postgres:17

RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        curl \
        etcd-client \
        etcd-server \
        gettext-base \
        patroni \
        python3-pip \
    && pip3 install --break-system-packages --no-cache-dir python-etcd \
    && rm -rf /var/lib/apt/lists/*

COPY entrypoint.sh /usr/local/bin/patroni-entrypoint.sh
COPY patroni.yml.template /etc/patroni/patroni.yml.template
COPY post-bootstrap.sh /etc/patroni/post-bootstrap.sh

RUN chmod +x /usr/local/bin/patroni-entrypoint.sh /etc/patroni/post-bootstrap.sh

ENTRYPOINT ["/usr/local/bin/patroni-entrypoint.sh"]
