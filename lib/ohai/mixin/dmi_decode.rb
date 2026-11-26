# frozen_string_literal: true
#
# Author:: Tim Smith <tsmith@chef.io>
# Copyright:: Copyright (c) 2009-2026 Progress Software Corporation and/or its subsidiaries or affiliates. All Rights Reserved.
# License:: Apache License, Version 2.0
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
# http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# http://www.dmo.ca/blog/detecting-virtualization-on-linux
module ::Ohai::Mixin::DmiDecode
  def guest_from_dmi_data(manufacturer, product, version)
    case manufacturer
    when /OpenStack/
      return "openstack"
    when /^innotek GmbH/
      # VirtualBox's system vendor. Its product is the host's when the VM has
      # DmiUseHostInfo set, so the VirtualBox product check below misses it.
      return "vbox"
    when /^KubeVirt/
      return "kvm"
    when /^Nutanix/
      # virt-what also requires the AHV product before reporting nutanix_ahv
      return "kvm" if product.to_s.start_with?("AHV")
    when /^oVirt/
      return "kvm"
    when /^Bochs/
      return "bochs"
    when /Xen/
      return "xen"
    when /VMware/
      return "vmware"
    when /Microsoft/
      return "hyperv" if product.to_s.include?("Virtual Machine")
    when /Amazon EC2/
      return "amazonec2"
    when /QEMU/
      return "kvm"
    when /Veertu/
      return "veertu"
    when /Parallels/
      return "parallels"
    when /Apple/
      # Apple's Virtualization.framework (used by Lima, UTM, Tart and Docker
      # Desktop on macOS); real Mac hardware running Linux reports a Mac model
      return "apple" if product.to_s.include?("Virtualization")
    end

    case product
    when /VirtualBox/
      return "vbox"
    when /OpenStack/ # yes this is here twice. Product catches Red Hat's version
      return "openstack"
    when /(KVM|RHEV)/
      return "kvm"
    when /BHYVE/
      return "bhyve"
    when /^Google Compute Engine/
      return "gce"
    when /^Alibaba Cloud ECS/
      return "alibaba"
    end

    nil # doesn't look like a virt
  end
end
