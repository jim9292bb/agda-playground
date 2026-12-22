import { resolveProfileLibraries } from '$lib/controller.svelte'

/**
 * How the environment pickers name a deploy profile: its Agda version and
 * its libraries with theirs.
 * @param {import('$lib/controller.svelte').DeployProfile} profile
 */
export function describeEnvironment(profile) {
  const libs = resolveProfileLibraries(profile)
    .map(lib => [lib.label ?? lib.name, lib.version].filter(Boolean).join(' '))
  const name = `Agda ${profile.als}`
  return { label: profile.label, name, libs: libs.join(' · '), summary: [name, ...libs].join(' · ') }
}
