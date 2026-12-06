//
//  CastCrew.swift
//  cascade
//

import Foundation
import JellyfinAPI

/// A single credit entry for a person associated with a movie or series.
///
/// Each entry is one person x one production role, preserving the
/// server-provided ordering. A person listed with multiple roles appears once
/// per role, so no credit is lost.
struct PersonCredit: Equatable {
    /// Jellyfin person id (used for the portrait URL). May be missing.
    let id: String?
    /// Display name (never empty; entries without a name are excluded).
    let name: String
    /// Server-provided role or character name.
    let role: String?
    /// Server-provided person type (Actor, Director, Writer, ...).
    let type: PersonKind?
    /// Server-provided primary image tag, used for portrait cache invalidation.
    let primaryImageTag: String?

    var displayRole: String? {
        if let role = role?.trimmingCharacters(in: .whitespacesAndNewlines), !role.isEmpty {
            return role
        }
        guard let type, type != .actor, type != .guestStar, type != .unknown else { return nil }
        return type.rawValue
    }
}

/// Cast and crew credits split from a BaseItemDto's people array.
///
/// Cast: Actor and GuestStar. Crew: Director, Writer, Producer and every other
/// applicable production role. People whose type is missing or Unknown cannot
/// be classified and are excluded from both lists; they remain available in the
/// raw people array.
struct CastCrew: Equatable {
    let cast: [PersonCredit]
    let crew: [PersonCredit]

    init(people: [BaseItemPerson]?) {
        var cast: [PersonCredit] = []
        var crew: [PersonCredit] = []

        for person in people ?? [] {
            let name = person.name?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let name, !name.isEmpty else { continue }

            let credit = PersonCredit(
                id: person.id,
                name: name,
                role: person.role,
                type: person.type,
                primaryImageTag: person.primaryImageTag
            )

            switch person.type {
            case .actor, .guestStar:
                cast.append(credit)
            case .unknown, nil:
                break
            default:
                crew.append(credit)
            }
        }

        self.cast = cast
        self.crew = crew
    }

    init(item: BaseItemDto) {
        self.init(people: item.people)
    }
}

/// A production role and the (deduplicated) names of people with that role.
struct CrewRoleGroup: Equatable {
    let role: String
    let names: [String]
}

extension CastCrew {
    /// Groups crew credits by their production role, preserving server order
    /// within each group and deduping identical name + role combinations.
    ///
    /// Director, Writer, Producer and Executive Producer lead the ordering;
    /// other roles follow in order of first appearance. People with multiple
    /// roles appear under each applicable role.
    static func group(byRole crew: [PersonCredit]) -> [CrewRoleGroup] {
        var order: [String] = []
        var namesByRole: [String: [String]] = [:]

        for credit in crew {
            let role = credit.displayRole ?? credit.type?.rawValue ?? "Other"

            if namesByRole[role] == nil {
                order.append(role)
            }
            var names = namesByRole[role] ?? []
            if !names.contains(credit.name) {
                names.append(credit.name)
            }
            namesByRole[role] = names
        }

        func primaryRank(_ role: String) -> Int? {
            let key = role.lowercased()
            let primary = ["director", "writer", "producer", "executive producer"]
            if let index = primary.firstIndex(of: key) {
                return index
            }
            // "Executive Producer" also contains "producer" — the exact-match
            // above already handles it; nothing else to do.
            return nil
        }

        let sorted = order.sorted { lhs, rhs in
            let lhsRank = primaryRank(lhs)
            let rhsRank = primaryRank(rhs)
            if let lhsRank, let rhsRank { return lhsRank < rhsRank }
            if lhsRank != nil { return true }
            if rhsRank != nil { return false }
            // Stable: keep server order of first appearance.
            return order.firstIndex(of: lhs)! < order.firstIndex(of: rhs)!
        }

        return sorted.map { CrewRoleGroup(role: $0, names: namesByRole[$0] ?? []) }
    }
}

extension CastCrew {
    /// Groups this cast-crew split's crew credits by production role.
    func crewByRole() -> [CrewRoleGroup] {
        CastCrew.group(byRole: crew)
    }
}

extension BaseItemDto {
    /// Studio names supplied by the server, in server order.
    ///
    /// Empty entries are dropped; duplicates are kept (they are what the
    /// server reported). Returns an empty array when the server supplied no
    /// studios.
    var studioNames: [String] {
        (studios ?? []).compactMap { $0.name?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// Production locations are supplied by Jellyfin's item metadata.
    var originRegions: [String] {
        (productionLocations ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
