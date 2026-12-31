control 'default' do
  %w(
    80
    443
  ).each do |p|
    describe port p do
      it { should be_listening }
      its('addresses') { should eq %w(0.0.0.0 ::) }
      its('processes') { should eq %w(nginx) }
    end
  end

  describe port 8065 do
    it { should be_listening }
    its('addresses') { should eq %w(127.0.0.1) }
  end

  describe port 8443 do
    it { should be_listening }
    its('protocols') { should include 'tcp' }
    its('protocols') { should include 'udp' }
  end

  describe command 'iptables -S DOCKER-USER' do
    its('stdout') { should match /-p tcp .*--ctorigdstport 8443 -j ACCEPT/ }
    its('stdout') { should match /-p udp .*--ctorigdstport 8443 -j ACCEPT/ }
    its('stdout') { should match /--ctstate DNAT -j osl_only/ }
  end

  describe http(
    'http://localhost',
    headers: { 'Host' => 'mm.example.org' }
  ) do
    its('status') { should cmp 301 }
    its('headers.location') { should cmp 'https://mm.example.org/' }
  end

  describe http(
    'https://localhost',
    headers: { 'Host' => 'mm.example.org' },
    ssl_verify: false
  ) do
    its('status') { should cmp 200 }
  end

  describe json(
    content: http(
      'https://localhost/api/v4/system/ping',
      headers: { 'Host' => 'mm.example.org' },
      ssl_verify: false
    ).body
  ) do
    its('status') { should cmp 'OK' }
  end

  describe docker_container 'mattermost-mattermost-1' do
    it { should be_running }
    its('image') { should eq 'mattermost/mattermost-team-edition:10.11' }
  end

  describe command 'echo | openssl s_client -connect 127.0.0.1:443 -servername mm.example.org 2>/dev/null' do
    its('stdout') { should match(/CN ?= ?mm.example.org/) }
    its('stdout') { should match(/CN ?= ?Pebble Intermediate CA/) }
  end

  describe command "sh -c 'sleep 1 && cat /var/log/nginx/mm.tls.log'" do
    its('stdout') { should match(/ TLSv1\.[23] \S+ "/) }
  end

  describe command 'logrotate -d /etc/logrotate.d/nginx-mm-tls' do
    its('exit_status') { should eq 0 }
  end

  describe file '/run/nginx.pid' do
    it { should exist }
  end

  describe file '/etc/pki/tls/mattermost.crt' do
    it { should exist }
    its('mode') { should cmp '0644' }
    its('content') { should match /-----BEGIN CERTIFICATE-----/ }
  end

  describe file '/etc/pki/tls/mattermost.key' do
    it { should exist }
    its('mode') { should cmp '0400' }
    its('content') { should match /-----BEGIN RSA PRIVATE KEY-----/ }
  end

  describe directory '/var/www/acme' do
    it { should exist }
  end

  %w(rsync tar).each do |p|
    describe package p do
      it { should be_installed }
    end
  end

  describe file '/usr/local/bin/mmctl' do
    its('link_path') { should eq '/opt/mattermost/bin/mmctl' }
  end

  describe command '/usr/local/bin/mmctl version' do
    its('exit_status') { should eq 0 }
    its('stdout') { should match /Version:\s+10.11.8/ }
  end

  describe directory '/var/lib/mattermost/volumes/app/mattermost' do
    its('uid') { should eq 2000 }
    its('gid') { should eq 2000 }
  end

  %w(
    bleve-indexes
    client
    client/plugins
    config
    data
    logs
    plugins
  ).each do |d|
    describe directory "/var/lib/mattermost/volumes/app/mattermost/#{d}" do
      its('uid') { should eq 2000 }
      its('gid') { should eq 2000 }
    end
  end

  describe file '/var/lib/mattermost/.env' do
    it { should exist }
    its('content') { should match /^MATTERMOST_IMAGE=mattermost-team-edition$/ }
    its('content') { should match /^MATTERMOST_IMAGE_TAG=10.11$/ }
    its('content') { should match /^DOMAIN=mm.example.org$/ }
    its('content') { should match /^TZ=UTC$/ }
  end
end
