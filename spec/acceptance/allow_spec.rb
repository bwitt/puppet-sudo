# frozen_string_literal: true

require 'spec_helper_acceptance'

describe 'sudo::allow class' do
  let(:users_pp) do
    <<-PP
    group { 'sudogrp':
      ensure => present,
    }
    ->
    user { 'sudouser':
      ensure     => present,
      gid        => 'sudogrp',
      groups     => ['sudogrp'],
      home       => '/home/sudouser',
      shell      => '/bin/bash',
      managehome => true,
      membership => minimum,
    }
    ->
    class { 'sudo':
      purge               => false,
      config_file_replace => false,
    }
    PP
  end

  context 'with add_users and add_groups' do
    it 'grants sudo access to the user and the group' do
      pp = users_pp + <<-PP
      class { 'sudo::allow':
        add_users  => ['sudouser'],
        add_groups => ['sudogrp'],
      }
      PP

      apply_manifest(pp, catch_failures: true)
      expect(apply_manifest(pp, catch_failures: true).exit_code).to be_zero
    end

    describe file('/etc/sudoers.d/10_sudo_users_groups') do
      it { is_expected.to be_file }
      it { is_expected.to be_mode 440 }
      it { is_expected.to be_owned_by 'root' }
      it { is_expected.to be_grouped_into 'root' }
      its(:content) { is_expected.to match %r{^# This file is managed by Puppet\. All changes will be reverted} }
      its(:content) { is_expected.to match %r{^sudouser ALL=\(ALL\) ALL$} }
      its(:content) { is_expected.to match %r{^%sudogrp ALL=\(ALL\) ALL$} }
    end

    describe command('visudo -c') do
      its(:exit_status) { is_expected.to eq 0 }
    end

    describe command('sudo -l -U sudouser') do
      its(:stdout) { is_expected.to match %r{\(ALL(?::\s*ALL)?\)\s+ALL} }
      its(:exit_status) { is_expected.to eq 0 }
    end
  end

  context 'with replace_users and replace_groups' do
    it 'overrides add_users and add_groups' do
      pp = users_pp + <<-PP
      user { 'replaceuser':
        ensure     => present,
        home       => '/home/replaceuser',
        shell      => '/bin/bash',
        managehome => true,
        membership => minimum,
      }
      ->
      class { 'sudo::allow':
        add_users      => ['sudouser'],
        add_groups     => ['sudogrp'],
        replace_users  => ['replaceuser'],
        replace_groups => [],
      }
      PP

      apply_manifest(pp, catch_failures: true)
      expect(apply_manifest(pp, catch_failures: true).exit_code).to be_zero
    end

    describe file('/etc/sudoers.d/10_sudo_users_groups') do
      its(:content) { is_expected.to match %r{^replaceuser ALL=\(ALL\) ALL$} }
      its(:content) { is_expected.not_to match %r{^sudouser ALL=\(ALL\) ALL$} }
      its(:content) { is_expected.not_to match %r{^%sudogrp ALL=\(ALL\) ALL$} }
    end

    describe command('sudo -l -U replaceuser') do
      its(:stdout) { is_expected.to match %r{\(ALL(?::\s*ALL)?\)\s+ALL} }
      its(:exit_status) { is_expected.to eq 0 }
    end
  end
end
