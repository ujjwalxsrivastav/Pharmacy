/// Static state → city → area lists for the pharmacy sign-up dropdowns.
///
/// These lists are local on purpose: registration must work with no network
/// read, and the app already writes `cities/{city}/areas/{area}` documents
/// from whatever the user picks.
class IndiaLocations {
  IndiaLocations._();

  static const List<String> states = [
    'Andaman and Nicobar Islands',
    'Andhra Pradesh',
    'Arunachal Pradesh',
    'Assam',
    'Bihar',
    'Chandigarh',
    'Chhattisgarh',
    'Dadra and Nagar Haveli and Daman and Diu',
    'Delhi',
    'Goa',
    'Gujarat',
    'Haryana',
    'Himachal Pradesh',
    'Jammu and Kashmir',
    'Jharkhand',
    'Karnataka',
    'Kerala',
    'Ladakh',
    'Lakshadweep',
    'Madhya Pradesh',
    'Maharashtra',
    'Manipur',
    'Meghalaya',
    'Mizoram',
    'Nagaland',
    'Odisha',
    'Puducherry',
    'Punjab',
    'Rajasthan',
    'Sikkim',
    'Tamil Nadu',
    'Telangana',
    'Tripura',
    'Uttar Pradesh',
    'Uttarakhand',
    'West Bengal',
  ];

  static const Map<String, List<String>> _cities = {
    'Andaman and Nicobar Islands': ['Port Blair'],
    'Andhra Pradesh': ['Visakhapatnam', 'Vijayawada', 'Guntur', 'Tirupati'],
    'Arunachal Pradesh': ['Itanagar', 'Pasighat', 'Tawang'],
    'Assam': ['Guwahati', 'Dibrugarh', 'Silchar', 'Jorhat'],
    'Bihar': ['Patna', 'Gaya', 'Bhagalpur', 'Muzaffarpur'],
    'Chandigarh': ['Chandigarh'],
    'Chhattisgarh': ['Raipur', 'Bilaspur', 'Durg', 'Bhilai'],
    'Dadra and Nagar Haveli and Daman and Diu': ['Silvassa', 'Daman', 'Diu'],
    'Delhi': ['New Delhi', 'North Delhi', 'South Delhi', 'West Delhi', 'East Delhi'],
    'Goa': ['Panaji', 'Margao', 'Vasco da Gama', 'Mapusa'],
    'Gujarat': ['Ahmedabad', 'Surat', 'Vadodara', 'Rajkot', 'Gandhinagar'],
    'Haryana': ['Gurugram', 'Faridabad', 'Panipat', 'Ambala'],
    'Himachal Pradesh': ['Shimla', 'Dharamshala', 'Solan', 'Mandi'],
    'Jammu and Kashmir': ['Srinagar', 'Jammu', 'Anantnag', 'Baramulla'],
    'Jharkhand': ['Ranchi', 'Jamshedpur', 'Dhanbad', 'Bokaro'],
    'Karnataka': ['Bengaluru', 'Mysuru', 'Mangaluru', 'Hubballi'],
    'Kerala': ['Thiruvananthapuram', 'Kochi', 'Kozhikode', 'Thrissur'],
    'Ladakh': ['Leh', 'Kargil'],
    'Lakshadweep': ['Kavaratti'],
    'Madhya Pradesh': ['Bhopal', 'Indore', 'Gwalior', 'Jabalpur'],
    'Maharashtra': ['Mumbai', 'Pune', 'Nagpur', 'Nashik', 'Thane'],
    'Manipur': ['Imphal', 'Thoubal'],
    'Meghalaya': ['Shillong', 'Tura'],
    'Mizoram': ['Aizawl', 'Lunglei'],
    'Nagaland': ['Kohima', 'Dimapur'],
    'Odisha': ['Bhubaneswar', 'Cuttack', 'Rourkela', 'Puri'],
    'Puducherry': ['Puducherry', 'Karaikal'],
    'Punjab': ['Ludhiana', 'Amritsar', 'Jalandhar', 'Patiala'],
    'Rajasthan': ['Jaipur', 'Jodhpur', 'Udaipur', 'Kota'],
    'Sikkim': ['Gangtok', 'Namchi'],
    'Tamil Nadu': ['Chennai', 'Coimbatore', 'Madurai', 'Tiruchirappalli'],
    'Telangana': ['Hyderabad', 'Warangal', 'Nizamabad', 'Karimnagar'],
    'Tripura': ['Agartala', 'Udaipur'],
    'Uttar Pradesh': ['Lucknow', 'Noida', 'Ghaziabad', 'Kanpur', 'Varanasi', 'Agra'],
    'Uttarakhand': ['Dehradun', 'Haridwar', 'Rishikesh', 'Nainital', 'Haldwani'],
    'West Bengal': ['Kolkata', 'Howrah', 'Siliguri', 'Durgapur'],
  };

  static const Map<String, List<String>> _areas = {
    'Dehradun': ['Selaqui', 'Clement Town', 'Rajpur Road', 'Patel Nagar', 'Prem Nagar', 'Vikasnagar'],
    'Haridwar': ['Jwalapur', 'Kankhal', 'Bhupatwala', 'Ranipur'],
    'Rishikesh': ['Tapovan', 'Laxman Jhula', 'Muni Ki Reti', 'Rishikesh City'],
    'Nainital': ['Mallital', 'Tallital', 'Bhowali'],
    'Haldwani': ['Kathgodam', 'Mukhani', 'Rampur Road'],
    'New Delhi': ['Karol Bagh', 'Connaught Place', 'Lajpat Nagar', 'Dwarka', 'Rohini'],
    'South Delhi': ['Saket', 'Hauz Khas', 'Greater Kailash', 'Malviya Nagar'],
    'North Delhi': ['Model Town', 'Kamla Nagar', 'Civil Lines', 'Pitampura'],
    'West Delhi': ['Janakpuri', 'Rajouri Garden', 'Punjabi Bagh'],
    'East Delhi': ['Preet Vihar', 'Mayur Vihar', 'Laxmi Nagar'],
    'Gurugram': ['DLF Phase 1', 'Sector 14', 'Sohna Road', 'Palam Vihar'],
    'Noida': ['Sector 18', 'Sector 62', 'Greater Noida', 'Indirapuram'],
    'Ghaziabad': ['Vaishali', 'Kaushambi', 'Raj Nagar'],
    'Lucknow': ['Hazratganj', 'Gomti Nagar', 'Aliganj', 'Indira Nagar'],
    'Kanpur': ['Swaroop Nagar', 'Civil Lines', 'Kalyanpur'],
    'Varanasi': ['Lanka', 'Godowlia', 'Sigra', 'Bhelupur'],
    'Agra': ['Tajganj', 'Sanjay Place', 'Dayalbagh'],
    'Mumbai': ['Andheri', 'Bandra', 'Dadar', 'Borivali', 'Thane'],
    'Pune': ['Kothrud', 'Hinjewadi', 'Koregaon Park', 'Hadapsar'],
    'Thane': ['Ghodbunder Road', 'Naupada', 'Wagle Estate'],
    'Nagpur': ['Dharampeth', 'Sitabuldi', 'Manish Nagar'],
    'Nashik': ['Gangapur Road', 'College Road', 'Panchavati'],
    'Bengaluru': ['Koramangala', 'Indiranagar', 'Whitefield', 'Jayanagar', 'Hebbal'],
    'Mysuru': ['Vijayanagar', 'Kuvempunagar', 'Sayyaji Rao Road'],
    'Hyderabad': ['Banjara Hills', 'Jubilee Hills', 'Kukatpally', 'Secunderabad'],
    'Chennai': ['T. Nagar', 'Anna Nagar', 'Adyar', 'Velachery'],
    'Kolkata': ['Salt Lake', 'Park Street', 'Gariahat', 'Howrah'],
    'Ahmedabad': ['Navrangpura', 'Satellite', 'Bopal', 'Maninagar'],
    'Jaipur': ['Malviya Nagar', 'Vaishali Nagar', 'C-Scheme', 'Mansarovar'],
    'Bhopal': ['Arera Colony', 'MP Nagar', 'Kolar Road'],
    'Indore': ['Vijay Nagar', 'Palasia', 'Sudama Nagar'],
    'Patna': ['Kankarbagh', 'Boring Road', 'Patliputra'],
    'Guwahati': ['Zoo Road', 'Six Mile', 'Beltola'],
    'Bhubaneswar': ['Saheed Nagar', 'Jaydev Vihar', 'Patia'],
    'Chandigarh': ['Sector 17', 'Sector 22', 'Sector 35'],
    'Kochi': ['Kakkanad', 'Fort Kochi', 'Edappally'],
  };

  static const List<String> _fallbackAreas = [
    'Main Market',
    'Civil Lines',
    'Bus Stand Area',
    'Old City',
    'Industrial Area',
  ];

  static List<String> citiesFor(String? state) {
    if (state == null || state.isEmpty) return const [];
    return _cities[state] ?? const [];
  }

  static List<String> areasFor(String? city) {
    if (city == null || city.isEmpty) return const [];
    return _areas[city] ?? _fallbackAreas;
  }
}
