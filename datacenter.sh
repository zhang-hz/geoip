#!/bin/bash
# Append the cloud/CDN/region IP lists consumed by config.json's
# `{"type": "text", "action": "add", "args": { "inputDir": "./data" }}` input.
#
# Region policy for the 10 datacenter* lists:
#   - Africa / Middle East / Israel have no dedicated DC group in the personal
#     subscription, so they are folded into datacentereu (EMEA).
#   - AWS China regions are intentionally not part of the DC lists (country
#     rules decide their routing); AWS "GLOBAL" ranges belong to
#     anycastamazon; GCP scope "global" is covered by anycastgoogle.
#   - New cloud regions must be assigned explicitly below: an unlisted region
#     silently loses its DC_* classification.
#
# Sources are fetched with --fail: a failed download fails the build instead of
# silently producing an incomplete list.
set -euo pipefail

rm -rf ./tmp ./data
mkdir -p ./tmp ./data

fetch() { curl -fsSL --retry 3 --retry-delay 2 --max-time 300 -o "$2" "$1"; }
gcp() { jq --raw-output ".prefixes[] | select(.scope | $2) | .ipv4Prefix,.ipv6Prefix | select(. != null)" ./tmp/gce.json >> "./data/$1"; }
aws() { jq --raw-output ".prefixes[],.ipv6_prefixes[] | select($2) | .ip_prefix,.ipv6_prefix | select(. != null)" ./tmp/aws.json >> "./data/$1"; }
azure() { jq --raw-output ".values[] | select($2) | .properties.addressPrefixes[] | select(. != null)" ./tmp/azure.json >> "./data/$1"; }

########## Google Cloud (GCP) ##########
fetch https://www.gstatic.com/ipranges/cloud.json ./tmp/gce.json
gcp datacenterna 'startswith("us") or startswith("northamerica")'
gcp datacentersa 'startswith("southamerica")'
gcp datacentereu 'startswith("europe")'
# EMEA (Africa / Middle East) has no DC group of its own -> datacentereu
gcp datacentereu 'IN("africa-south1","me-central1","me-central2","me-west1")'
gcp datacenterin 'IN("asia-south1","asia-south2")'
gcp datacenterse 'startswith("asia-southeast")'
gcp datacentertw 'startswith("asia-east1")'
gcp datacenterhk 'startswith("asia-east2")'
gcp datacenterjp 'startswith("asia-northeast1") or startswith("asia-northeast2")'
gcp datacenterkr 'startswith("asia-northeast3")'
gcp datacenterau 'startswith("australia")'
# GCP scope "global" is covered by anycastgoogle below.

fetch https://www.gstatic.com/ipranges/goog.json ./tmp/google.json
jq --raw-output '.prefixes[].ipv4Prefix,.prefixes[].ipv6Prefix | select(. != null)' ./tmp/google.json >> ./data/anycastgoogle

########## Amazon Web Services (AWS) ##########
fetch https://ip-ranges.amazonaws.com/ip-ranges.json ./tmp/aws.json
aws datacenterna '(.region | startswith("us") or startswith("ca")) or .region == "mx-central-1"'
aws datacentersa '.region | startswith("sa")'
aws datacentereu '.region | startswith("eu")'
# EMEA (Africa / Middle East / Israel) has no DC group of its own -> datacentereu
aws datacentereu '.region | IN("af-south-1","il-central-1","me-central-1","me-south-1","me-west-1")'
aws datacenterin '.region | IN("ap-south-1","ap-south-2")'
# Southeast Asia: Singapore / Jakarta / Malaysia / Thailand
aws datacenterse '.region | IN("ap-southeast-1","ap-southeast-3","ap-southeast-5","ap-southeast-7")'
# Oceania: Sydney / Melbourne / New Zealand
aws datacenterau '.region | IN("ap-southeast-2","ap-southeast-4","ap-southeast-6")'
aws datacenterhk '.region == "ap-east-1"'
aws datacentertw '.region == "ap-east-2"'
# Tokyo edge range served from the Taipei border group
aws datacentertw '(.region == "ap-northeast-1") and (.network_border_group | startswith("ap-northeast-1-tpe"))'
# Tokyo / Osaka incl. Wavelength zones; exclude the Taipei border group above
# and the Cheongju (KR) Wavelength zone handled below.
aws datacenterjp '(.region | IN("ap-northeast-1","ap-northeast-2")) and ((.network_border_group | startswith("ap-northeast-1-tpe")) | not) and ((.network_border_group | startswith("ap-northeast-2-wl1-cjj")) | not)'
# Osaka + Cheongju (KR) Wavelength zone
aws datacenterkr '(.region == "ap-northeast-3") or ((.region == "ap-northeast-2") and (.network_border_group | startswith("ap-northeast-2-wl1-cjj")))'
aws anycastamazon '.region == "GLOBAL"'
# AWS China (cn-north-1 / cn-northwest-1) is intentionally left out of the DC
# lists; country / direct rules decide its routing.

########## Microsoft Azure ##########
fetch https://raw.githubusercontent.com/jensihnow/AzurePublicIPAddressRanges/main/ServiceTags_Public.json ./tmp/azure.json
azure datacenterna '.properties.region | IN("eastus","eastus2","eastus3","centralus","northcentralus","southcentralus","southcentralus2","westus","westus2","westus3","westcentralus","southwestus","southeastus","southeastus3","southeastus5","northeastus5","centraluseuap","eastus2euap","usstagec","usstagee","canadacentral","canadaeast","mexicocentral")'
azure datacentersa '.properties.region | IN("brazilsouth","brazilne","brazilse","chilec")'
azure datacentereu '.properties.region | IN("westeurope","northeurope","northeurope2","centralfrance","southfrance","uksouth","ukwest","germanyn","germanywc","norwaye","norwayw","switzerlandn","switzerlandw","austriaeast","belgiumcentral","denmarkeast","italynorth","polandcentral","spaincentral","swedencentral","swedensouth")'
# EMEA (Middle East / Africa / Israel) has no DC group of its own -> datacentereu
azure datacentereu '.properties.region | IN("israelcentral","israelnorthwest","qatarcentral","saudiarabiaeast","uaecentral","uaenorth","southafricanorth","southafricawest")'
azure datacenterin '.properties.region | IN("centralindia","southindia","westindia","indiasouthcentral","jioindiacentral","jioindiawest")'
azure datacenterse '.properties.region | IN("southeastasia","southeastasia3","indonesiacentral","malaysiawest","malaysiasouth")'
azure datacenterhk '.properties.region | IN("eastasia")'
azure datacenterjp '.properties.region | IN("japaneast","japanwest")'
azure datacenterkr '.properties.region | IN("koreacentral","koreasouth")'
azure datacentertw '.properties.region | IN("taiwannorth","taiwannorthwest")'
azure datacenterau '.properties.region | IN("australiacentral","australiacentral2","australiaeast","australiasoutheast","newzealandnorth")'
azure anycastazure '.name | contains("Front")'

########## Akamai ##########
# SecOps list is third-party (derived from registry data, IPv4 only), so merge
# Akamai's official aggregated CIDR publications on top. The converter
# collapses the overlapping prefixes, so plain concatenation is enough.
fetch https://raw.githubusercontent.com/SecOps-Institute/Akamai-ASN-and-IPs-List/master/akamai_ip_cidr_blocks.lst ./data/akamai
# The downloaded files do not reliably end with a newline; insert separators so
# concatenation cannot merge two prefixes into one line.
printf '\n' >> ./data/akamai
{
  curl -fsSL --retry 3 --retry-delay 2 --max-time 120 https://techdocs.akamai.com/property-manager/pdfs/akamai_ipv4_CIDRs.txt
  printf '\n'
  curl -fsSL --retry 3 --retry-delay 2 --max-time 120 https://techdocs.akamai.com/property-manager/pdfs/akamai_ipv6_CIDRs.txt
  printf '\n'
} >> ./data/akamai

########## Service-level gaps in upstream lists ##########
# Prefixes announced by the service's own ASN (verified via RIPEstat) but not
# yet present in the upstream/official list used above.

# Cloudflare Spectrum (AS209242), missing from cloudflare.com/ips
printf '%s\n' '104.234.239.0/24' '154.84.16.0/21' '154.84.24.0/22' >> ./data/cloudflare

# Fastly (AS54113) new IPv6 range not yet in api.fastly.com/public-ip-list
printf '%s\n' '2620:11a:c020::/48' >> ./data/fastly
