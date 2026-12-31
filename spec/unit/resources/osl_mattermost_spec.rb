require_relative '../../spec_helper'

describe 'mattermost_test::default' do
  platform 'almalinux'
  cached(:subject) { chef_run }
  step_into :osl_mattermost, :osl_firewall_docker

  before do
    stub_data_bag_item('nginx', 'dhparam').and_return(
      'id' => 'dhparam',
      'key' => 'dh param key'
    )
    stub_command('iptables -C INPUT -j REJECT --reject-with icmp-host-prohibited 2>/dev/null').and_return(true)
  end

  %w(
    osl-acme
    osl-docker
    osl-git
    osl-nginx
  ).each do |r|
    it { is_expected.to include_recipe r }
  end

  it do
    is_expected.to create_acme_selfsigned('mm.example.org').with(
      crt: '/etc/pki/tls/mattermost.crt',
      key: '/etc/pki/tls/mattermost.key'
    )
  end

  it { expect(chef_run.acme_selfsigned('mm.example.org')).to notify('nginx_service[osuosl]').to(:restart).immediately }

  it do
    is_expected.to create_cookbook_file('/etc/nginx/conf.d/mattermost.conf').with(
      source: 'nginx.conf.erb',
      cookbook: 'osl-mattermost'
    )
  end

  it do
    expect(chef_run.cookbook_file('/etc/nginx/conf.d/mattermost.conf')).to \
      notify('nginx_service[osuosl]').to(:restart).immediately
  end

  it do
    is_expected.to enable_logrotate_app('nginx-mm-tls').with(
      path: '"/var/log/nginx/mm.tls.log"',
      frequency: 'daily',
      rotate: 30,
      postrotate: '[ ! -f /run/nginx.pid ] || kill -USR1 $(cat /run/nginx.pid)'
    )
  end

  it { is_expected.to create_directory('/var/www/acme').with(recursive: true) }

  it do
    is_expected.to create_acme_certificate('mm.example.org').with(
      crt: '/etc/pki/tls/mattermost.crt',
      key: '/etc/pki/tls/mattermost.key',
      wwwroot: '/var/www/acme'
    )
  end

  it do
    expect(chef_run.acme_certificate('mm.example.org')).to \
      notify('nginx_service[osuosl]').to(:restart).immediately
  end

  # Unified mode converges osl-docker as soon as it loads, so the ports must come first
  it do
    first = chef_run.find_resources(:osl_firewall_docker).first
    expect(first.public_ports).to eq %w(8443/tcp 8443/udp)
  end

  %w(ipv4 ipv6).each do |v|
    %w(tcp udp).each do |proto|
      it { is_expected.to create_iptables_rule("#{v} docker_user public 8443/#{proto}") }
    end
  end

  it { is_expected.to install_package %w(rsync tar) }

  context 'with public_ports set' do
    cached(:subject) { chef_run }
    override_attributes['mattermost_test'] = { 'public_ports' => %w(8443/udp) }

    it { expect(chef_run.find_resources(:osl_firewall_docker).first.public_ports).to eq %w(8443/udp) }
    it { is_expected.to create_iptables_rule('ipv4 docker_user public 8443/udp') }
    it { is_expected.to_not create_iptables_rule('ipv4 docker_user public 8443/tcp') }
  end

  it do
    is_expected.to cherry_pick_ark('mmctl').with(
      url: 'https://releases.mattermost.com/10.11.8/mattermost-10.11.8-linux-amd64.tar.gz',
      path: '/opt/mattermost',
      creates: 'mattermost/bin/mmctl'
    )
  end

  it { expect(chef_run.link('/usr/local/bin/mmctl')).to link_to('/opt/mattermost/bin/mmctl') }

  it do
    is_expected.to create_directory('/var/lib/mattermost/volumes/app/mattermost').with(
      owner: 2000,
      group: 2000,
      recursive: true
    )
  end

  it { is_expected.to create_cookbook_file('/var/lib/mattermost/docker-compose.yml').with(cookbook: 'osl-mattermost') }

  it do
    expect(chef_run.cookbook_file('/var/lib/mattermost/docker-compose.yml')).to \
      notify('osl_dockercompose[mattermost]').to(:rebuild)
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
    it do
      is_expected.to create_directory("/var/lib/mattermost/volumes/app/mattermost/#{d}").with(
        owner: 2000,
        group: 2000,
        recursive: true
      )
    end
  end

  it { is_expected.to pull_docker_image('mattermost/mattermost-team-edition').with(tag: '10.11') }
  it { expect(chef_run.docker_image('mattermost/mattermost-team-edition')).to notify('osl_dockercompose[mattermost]').to(:rebuild) }

  it do
    is_expected.to create_template('/var/lib/mattermost/.env').with(
      source: 'env.erb',
      cookbook: 'osl-mattermost',
      sensitive: true,
      variables: {
        db_host: '10.0.0.2',
        db_user: 'mattermost',
        db_password: 'mattermost',
        db_name: 'mattermost',
        edition: 'team',
        domain: 'mm.example.org',
        timezone: 'UTC',
        version: '10.11',
      }
    )
  end

  it { expect(chef_run.template('/var/lib/mattermost/.env')).to notify('osl_dockercompose[mattermost]').to(:rebuild) }
end
