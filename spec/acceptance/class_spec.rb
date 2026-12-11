# frozen_string_literal: true

require 'spec_helper_acceptance'

describe 'sudo class' do
  context 'with default parameters' do
    # Using puppet_apply as a helper
    it 'works with no errors' do
      pp = <<-PP
      class { 'sudo': }
      PP

      # Run it twice and test for idempotency
      apply_manifest(pp, catch_failures: true)
      apply_manifest(pp, catch_changes: true)
    end

    describe file('/etc/sudoers') do
      it { is_expected.to be_file }
      it { is_expected.to be_mode 440 }
      it { is_expected.to be_owned_by 'root' }
      it { is_expected.to be_grouped_into 'root' }
      its(:content) { is_expected.to match %r{^@includedir /etc/sudoers\.d$} }
    end

    describe command('visudo -c') do
      its(:exit_status) { is_expected.to eq 0 }
    end
  end

  context 'with purge enabled' do
    it 'removes unmanaged files from the config directory' do
      shell("printf '%s\\n' 'unmanaged ALL=(ALL) NOPASSWD: /bin/true' > /etc/sudoers.d/99_unmanaged")
      shell('chmod 0440 /etc/sudoers.d/99_unmanaged')

      pp = <<-PP
      class { 'sudo':
        config_file_replace => false,
      }
      PP

      apply_manifest(pp, catch_failures: true)
      expect(apply_manifest(pp, catch_failures: true).exit_code).to be_zero
    end

    describe file('/etc/sudoers.d/99_unmanaged') do
      it { is_expected.not_to exist }
    end
  end

  context 'with purge disabled' do
    it 'keeps unmanaged files in the config directory' do
      shell("printf '%s\\n' 'unmanaged ALL=(ALL) NOPASSWD: /bin/true' > /etc/sudoers.d/99_unmanaged")
      shell('chmod 0440 /etc/sudoers.d/99_unmanaged')

      pp = <<-PP
      class { 'sudo':
        purge               => false,
        config_file_replace => false,
      }
      PP

      apply_manifest(pp, catch_failures: true)
      expect(apply_manifest(pp, catch_failures: true).exit_code).to be_zero
    end

    describe file('/etc/sudoers.d/99_unmanaged') do
      it { is_expected.to be_file }
    end
  end

  context 'with config_file_replace disabled' do
    it 'leaves the existing sudoers file untouched' do
      shell("printf '%s\\n' '# puppet-acceptance-marker' >> /etc/sudoers")

      pp = <<-PP
      class { 'sudo':
        purge               => false,
        config_file_replace => false,
      }
      PP

      apply_manifest(pp, catch_failures: true)
      expect(apply_manifest(pp, catch_failures: true).exit_code).to be_zero
    end

    describe file('/etc/sudoers') do
      its(:content) { is_expected.to match %r{^# puppet-acceptance-marker$} }
    end
  end

  context 'with config_file_replace enabled' do
    it 'replaces the existing sudoers file' do
      pp = <<-PP
      class { 'sudo':
        purge               => false,
        config_file_replace => true,
      }
      PP

      apply_manifest(pp, catch_failures: true)
      expect(apply_manifest(pp, catch_failures: true).exit_code).to be_zero
    end

    describe file('/etc/sudoers') do
      its(:content) { is_expected.not_to match %r{puppet-acceptance-marker} }
      its(:content) { is_expected.to match %r{^@includedir /etc/sudoers\.d$} }
    end

    describe command('visudo -c') do
      its(:exit_status) { is_expected.to eq 0 }
    end
  end

  context 'with extra_include_dirs' do
    it 'adds an includedir line for every extra directory' do
      pp = <<-PP
      file { ['/etc/sudoers.d.extra', '/opt/extra-sudoers']:
        ensure => directory,
      }
      ->
      class { 'sudo':
        purge              => false,
        extra_include_dirs => ['/etc/sudoers.d.extra', '/opt/extra-sudoers'],
      }
      PP

      apply_manifest(pp, catch_failures: true)
      expect(apply_manifest(pp, catch_failures: true).exit_code).to be_zero
    end

    describe file('/etc/sudoers') do
      its(:content) { is_expected.to match %r{^@includedir /etc/sudoers\.d$} }
      its(:content) { is_expected.to match %r{^@includedir /etc/sudoers\.d\.extra$} }
      its(:content) { is_expected.to match %r{^@includedir /opt/extra-sudoers$} }
    end

    describe command('visudo -c') do
      its(:exit_status) { is_expected.to eq 0 }
    end
  end

  context 'with a configs hash' do
    it 'creates and removes the files described by the hash' do
      create_pp = <<-PP
      class { 'sudo':
        purge               => false,
        config_file_replace => false,
        configs             => {
          'web'  => {
            'priority' => 20,
            'content'  => '%web ALL=(ALL) NOPASSWD: ALL',
          },
          'joe'  => {
            'priority' => 60,
            'content'  => 'joe ALL=(ALL) NOPASSWD: /bin/true',
          },
          'temp' => {
            'content' => 'tempuser ALL=(ALL) NOPASSWD: /bin/true',
          },
        },
      }
      PP

      apply_manifest(create_pp, catch_failures: true)
      expect(apply_manifest(create_pp, catch_failures: true).exit_code).to be_zero

      expect(file('/etc/sudoers.d/20_web')).to be_file
      expect(file('/etc/sudoers.d/20_web')).to be_mode 440
      expect(file('/etc/sudoers.d/60_joe')).to be_file
      expect(file('/etc/sudoers.d/10_temp')).to be_file
      expect(file('/etc/sudoers.d/20_web').content).to match %r{^%web ALL=\(ALL\) NOPASSWD: ALL$}
      expect(file('/etc/sudoers.d/60_joe').content).to match %r{^joe ALL=\(ALL\) NOPASSWD: /bin/true$}
      expect(file('/etc/sudoers.d/10_temp').content).to match %r{^tempuser ALL=\(ALL\) NOPASSWD: /bin/true$}

      remove_pp = <<-PP
      class { 'sudo':
        purge               => false,
        config_file_replace => false,
        configs             => {
          'web'  => {
            'priority' => 20,
            'content'  => '%web ALL=(ALL) NOPASSWD: ALL',
          },
          'joe'  => {
            'ensure'   => 'absent',
            'priority' => 60,
            'content'  => 'joe ALL=(ALL) NOPASSWD: /bin/true',
          },
          'temp' => {
            'ensure'  => 'absent',
            'content' => 'tempuser ALL=(ALL) NOPASSWD: /bin/true',
          },
        },
      }
      PP

      apply_manifest(remove_pp, catch_failures: true)
      expect(apply_manifest(remove_pp, catch_failures: true).exit_code).to be_zero

      expect(file('/etc/sudoers.d/60_joe')).not_to be_file
      expect(file('/etc/sudoers.d/10_temp')).not_to be_file
      expect(file('/etc/sudoers.d/20_web')).to be_file
      expect(file('/etc/sudoers.d/20_web').content).to match %r{^%web ALL=\(ALL\) NOPASSWD: ALL$}

      shell('visudo -c')
    end
  end
end
