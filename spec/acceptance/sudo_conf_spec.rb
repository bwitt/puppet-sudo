# frozen_string_literal: true

require 'spec_helper_acceptance'

describe 'sudo::conf class' do
  context 'with default parameters' do
    # Using puppet_apply as a helper
    it 'works with no errors' do
      pp = <<-PP
      group { 'janedoe':
        ensure => present;
      }
      ->
      user { 'janedoe' :
        gid => 'janedoe',
        home => '/home/janedoe',
        shell => '/bin/bash',
        managehome => true,
        membership => minimum,
      }
      ->
      user { 'nosudoguy' :
        home => '/home/nosudoguy',
        shell => '/bin/bash',
        managehome => true,
        membership => minimum,
      }
      ->
      class {'sudo':
        purge               => false,
        config_file_replace => false,
      }
      ->
      sudo::conf { 'janedoe_nopasswd':
        content => "janedoe ALL=(ALL) NOPASSWD: ALL\n"
      }
      PP

      # Run it twice and test for idempotency
      apply_manifest(pp, catch_failures: true)
      apply_manifest(pp, catch_failures: true)
    end

    describe command("su - janedoe -c 'sudo echo Hello World'") do
      its(:stdout) { is_expected.to match %r{Hello World} }
      its(:exit_status) { is_expected.to eq 0 }
    end

    describe command("su - nosudoguy -c 'sudo echo Hello World'") do
      # classic sudo and sudo-rs (Ubuntu 26.04+) use different denial messages
      its(:stderr) { is_expected.to match %r{no tty present and no askpass program specified|a terminal is required to read the password|I'm sorry} }
      its(:exit_status) { is_expected.to eq 1 }
    end
  end

  { prefix: 'puppet_', suffix: '_puppet' }.each do |k, v|
    context "with ignore and #{k} set to #{v} specified managed file" do
      let(:purge_ignore) do
        if k == :prefix
          "[!#{v}]*"
        else
          "[*!#{v}]"
        end
      end

      target_fname = if k == :prefix
                       "/etc/sudoers.d/#{v}10_janedoe_nopasswd"
                     else
                       "/etc/sudoers.d/10_janedoe_nopasswd#{v}"
                     end

      describe command('touch /etc/sudoers.d/file-from-rpm'), :a do
        its(:exit_status) { is_expected.to eq 0 }
      end

      describe command('chmod 0440 /etc/sudoers.d/file-from-rpm') do
        its(:exit_status) { is_expected.to eq 0 }
      end

      it 'create a puppet managed file' do
        pp = <<-PP
        class {'sudo':
          #{k}         => '#{v}',
          purge_ignore => '#{purge_ignore}',
        }
        sudo::conf { 'janedoe_nopasswd':
          content => "janedoe ALL=(ALL) NOPASSWD: ALL\n"
        }
        PP

        # Run it twice and test for idempotency
        apply_manifest(pp, catch_failures: true)
        expect(apply_manifest(pp, catch_failures: true).exit_code).to be_zero
      end

      describe file(target_fname) do
        it { is_expected.to be_file }
        it { is_expected.to contain 'janedoe ALL=(ALL) NOPASSWD: ALL' }
      end

      describe file('/etc/sudoers.d/file-from-rpm') do
        it { is_expected.to exist }
      end
    end

    context "with ignore and #{k} set to #{v} specified without managed file" do
      let(:purge_ignore) do
        if k == :prefix
          "[!#{v}]*"
        else
          "[*!#{v}]"
        end
      end

      describe command('touch /etc/sudoers.d/file-from-rpm'), :b do
        its(:exit_status) { is_expected.to eq 0 }
      end

      describe command('chmod 0440 /etc/sudoers.d/file-from-rpm') do
        its(:exit_status) { is_expected.to eq 0 }
      end

      it 'without a puppet managed file' do
        pp = <<-PP
        class {'sudo':
          #{k}         => '#{v}',
          purge_ignore => '#{purge_ignore}',
        }
        PP
        # Run it twice and test for idempotency
        apply_manifest(pp, catch_failures: true)
        expect(apply_manifest(pp, catch_failures: true).exit_code).to be_zero
      end

      describe file('/etc/sudoers.d/file-from-rpm') do
        it { is_expected.to exist }
      end
    end
  end

  context 'with array content' do
    it 'writes every entry to its own line' do
      pp = <<-PP
      class { 'sudo':
        purge               => false,
        config_file_replace => false,
      }
      sudo::conf { 'array_content':
        content => [
          '%arraygroup ALL=(ALL) NOPASSWD: ALL',
          'arrayuser ALL=(ALL) NOPASSWD: /bin/true',
        ],
      }
      PP

      apply_manifest(pp, catch_failures: true)
      expect(apply_manifest(pp, catch_failures: true).exit_code).to be_zero
    end

    describe file('/etc/sudoers.d/10_array_content') do
      it { is_expected.to be_file }
      it { is_expected.to be_mode 440 }
      it { is_expected.to be_owned_by 'root' }
      it { is_expected.to be_grouped_into 'root' }
      its(:content) { is_expected.to eq "# This file is managed by Puppet; changes may be overwritten\n%arraygroup ALL=(ALL) NOPASSWD: ALL\narrayuser ALL=(ALL) NOPASSWD: /bin/true\n" }
    end

    describe command('visudo -c') do
      its(:exit_status) { is_expected.to eq 0 }
    end
  end

  context 'when removing a configuration' do
    it 'creates and then removes the configuration file' do
      create_pp = <<-PP
      class { 'sudo':
        purge               => false,
        config_file_replace => false,
      }
      sudo::conf { 'removable':
        content => "removableuser ALL=(ALL) NOPASSWD: /bin/true\\n",
      }
      PP

      apply_manifest(create_pp, catch_failures: true)
      expect(file('/etc/sudoers.d/10_removable')).to be_file
      expect(file('/etc/sudoers.d/10_removable').content).to match %r{^removableuser ALL=\(ALL\) NOPASSWD: /bin/true$}

      remove_pp = <<-PP
      class { 'sudo':
        purge               => false,
        config_file_replace => false,
      }
      sudo::conf { 'removable':
        ensure  => absent,
        content => "removableuser ALL=(ALL) NOPASSWD: /bin/true\\n",
      }
      PP

      apply_manifest(remove_pp, catch_failures: true)
      expect(apply_manifest(remove_pp, catch_failures: true).exit_code).to be_zero
      expect(file('/etc/sudoers.d/10_removable')).not_to be_file
    end
  end

  context 'with source' do
    it 'copies the source file without the managed header' do
      shell("printf '%s\\n' 'sourceuser ALL=(ALL) NOPASSWD: /bin/true' > /tmp/sudoers-source-rules")

      pp = <<-PP
      class { 'sudo':
        purge               => false,
        config_file_replace => false,
      }
      sudo::conf { 'from_source':
        source => 'file:///tmp/sudoers-source-rules',
      }
      PP

      apply_manifest(pp, catch_failures: true)
      expect(apply_manifest(pp, catch_failures: true).exit_code).to be_zero
    end

    describe file('/etc/sudoers.d/10_from_source') do
      it { is_expected.to be_file }
      it { is_expected.to be_mode 440 }
      its(:content) { is_expected.to eq "sourceuser ALL=(ALL) NOPASSWD: /bin/true\n" }
    end

    describe command('visudo -c') do
      its(:exit_status) { is_expected.to eq 0 }
    end
  end

  context 'with template' do
    it 'renders the given template' do
      shell("printf '%s\\n' 'templateuser ALL=(ALL) NOPASSWD: /bin/true' > /tmp/sudoers-snippet.erb")

      pp = <<-PP
      class { 'sudo':
        purge               => false,
        config_file_replace => false,
      }
      sudo::conf { 'from_template':
        template => '/tmp/sudoers-snippet.erb',
      }
      PP

      apply_manifest(pp, catch_failures: true)
      expect(apply_manifest(pp, catch_failures: true).exit_code).to be_zero
    end

    describe file('/etc/sudoers.d/10_from_template') do
      it { is_expected.to be_file }
      its(:content) { is_expected.to eq "templateuser ALL=(ALL) NOPASSWD: /bin/true\n" }
    end

    describe command('visudo -c') do
      its(:exit_status) { is_expected.to eq 0 }
    end
  end

  context 'with sudo_file_name' do
    it 'uses the custom file name' do
      pp = <<-PP
      user { 'appuser':
        ensure     => present,
        home       => '/home/appuser',
        shell      => '/bin/bash',
        managehome => true,
        membership => minimum,
      }
      ->
      class { 'sudo':
        purge               => false,
        config_file_replace => false,
      }
      ->
      sudo::conf { 'custom_named':
        sudo_file_name => 'app-sudoers',
        content        => "appuser ALL=(ALL) NOPASSWD: ALL\\n",
      }
      PP

      apply_manifest(pp, catch_failures: true)
      expect(apply_manifest(pp, catch_failures: true).exit_code).to be_zero
    end

    describe file('/etc/sudoers.d/app-sudoers') do
      it { is_expected.to be_file }
      it { is_expected.to be_mode 440 }
      its(:content) { is_expected.to match %r{^appuser ALL=\(ALL\) NOPASSWD: ALL$} }
    end

    describe file('/etc/sudoers.d/10_custom_named') do
      it { is_expected.not_to exist }
    end

    describe command('sudo -l -U appuser') do
      its(:stdout) { is_expected.to match %r{\(ALL(?::\s*ALL)?\)\s+NOPASSWD: ALL} }
      its(:exit_status) { is_expected.to eq 0 }
    end
  end

  context 'with a custom priority' do
    it 'prefixes the file name with the zero padded priority' do
      pp = <<-PP
      class { 'sudo':
        purge               => false,
        config_file_replace => false,
      }
      sudo::conf { 'priority_five':
        priority => 5,
        content  => "priorityfive ALL=(ALL) NOPASSWD: /bin/true\\n",
      }
      sudo::conf { 'priority_sixty':
        priority => 60,
        content  => "prioritysixty ALL=(ALL) NOPASSWD: /bin/true\\n",
      }
      sudo::conf { 'priority_hundred':
        priority => 100,
        content  => "priorityhundred ALL=(ALL) NOPASSWD: /bin/true\\n",
      }
      PP

      apply_manifest(pp, catch_failures: true)
      expect(apply_manifest(pp, catch_failures: true).exit_code).to be_zero
    end

    describe 'the generated file names' do
      it 'zero pads a single digit priority' do
        expect(file('/etc/sudoers.d/05_priority_five')).to be_file
      end

      it 'keeps a two digit priority' do
        expect(file('/etc/sudoers.d/60_priority_sixty')).to be_file
      end

      it 'keeps a three digit priority' do
        expect(file('/etc/sudoers.d/100_priority_hundred')).to be_file
      end
    end

    describe command('ls /etc/sudoers.d | grep priority') do
      its(:stdout) { is_expected.to eq "05_priority_five\n100_priority_hundred\n60_priority_sixty\n" }
    end

    describe command('visudo -c') do
      its(:exit_status) { is_expected.to eq 0 }
    end
  end

  context 'with validate_single enabled' do
    it 'rejects invalid content and keeps the previous file' do
      valid_pp = <<-PP
      class { 'sudo':
        purge               => false,
        config_file_replace => false,
        validate_single     => true,
      }
      sudo::conf { 'validated_entry':
        content => "validateduser ALL=(ALL) NOPASSWD: /bin/true\\n",
      }
      PP

      apply_manifest(valid_pp, catch_failures: true)
      expect(apply_manifest(valid_pp, catch_changes: true).exit_code).to be_zero

      invalid_pp = <<-PP
      class { 'sudo':
        purge               => false,
        config_file_replace => false,
        validate_single     => true,
      }
      sudo::conf { 'validated_entry':
        content => "this is not valid sudoers syntax\\n",
      }
      PP

      result = apply_manifest(invalid_pp, expect_failures: true)
      expect(result.output).to match %r{visudo|validate}i
    end

    describe file('/etc/sudoers.d/10_validated_entry') do
      its(:content) { is_expected.to match %r{^validateduser ALL=\(ALL\) NOPASSWD: /bin/true$} }
      its(:content) { is_expected.not_to match %r{not valid sudoers syntax} }
    end

    describe command('visudo -c') do
      its(:exit_status) { is_expected.to eq 0 }
    end
  end

  context 'with delete_on_error enabled' do
    it 'removes an invalid snippet when the global check fails' do
      pp = <<-PP
      class { 'sudo':
        purge               => false,
        config_file_replace => false,
      }
      sudo::conf { 'invalid_entry':
        content => "this is not valid sudoers syntax\\n",
      }
      PP

      apply_manifest(pp, expect_failures: true)
      shell('test ! -e /etc/sudoers.d/10_invalid_entry')
    end

    describe command('visudo -c') do
      its(:exit_status) { is_expected.to eq 0 }
    end
  end
end
